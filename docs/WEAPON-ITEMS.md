# Weapon items (hammer, spear, dagger, sword, axe): data, drops, visuals

Status: implemented as code and Lune tests; **nothing verified in Studio**. All stats are placeholders (`statsStatus = "placeholder-playtest-pending"`). Design: docs/WEAPON-ITEM-DESIGN.md.

## What exists

- `src/shared/Eldoria/WeaponDefs.luau`: 52 rows (8 hammers, 8 spears, 22 daggers, 10 swords, 4 axes), validated through `DefinitionRegistry` (`REGISTRY_SPEC`) in the Lune tests; the server runs `WeaponLoot.validate` for enemy drops at start (chests have no such gate). `ItemData` merges them as Tool items (ids like `HammerOrcMaul`, `SpearHuman`, `DaggerBanditBoot`, `SwordHumanArming`, `AxeOrcCleaver`, `SwordOrcSlab`, `AxeOrcWar`). The older hand-made IronSword, OldSword, WoodenSword and StoneAxe are not in this table.
- Swords and axes are one-handed (`hands = 1`) except SwordOrcSlab (O01), AxeOrcWar (O09) and AxeDwarfBearded (D08), whose specs say two-handed (`hands = 2`, the existing `twoHanded` path as HammerDwarfGreathammer: the offhand slot is blocked). SwordHumanBastard, SwordElfLeafBlade and SwordUndeadGrave (U01) are hand-and-a-half models (the leaf-blade and grave-sword specs say `oneAndHalf`; the bastard spec has no `hands` field, the arsenal describes a long grip) and count as one-handed; there is no such class. All seven `hands = 2` rows (with the three hammers and the halberd) swing with the left hand on the haft (`axe2h`, `hammer2h`, `spear2h`, `sword2h`; docs/MELEE-ANIMATION.md, Two-handed variants): checked offline only, UNVERIFIED in Studio. Footprints are the owner numbers whatever the length: sword 2x4, one-handed axe 2x3, two-handed axe 2x4, dagger 1x2. The axes have no `HarvestBonus`.
- Definition damage is `ItemData.Damage` = round(`row.damage` x class index), see "Reach, cooldown and damage"; `row.damage` is the sword-equivalent base (16 times a people factor, integer). With the instance layer (section Instances) the melee swing uses the resolved damage of the worn weapon's record and falls back to this value; the race `DamageMult` still applies afterwards, to mobs only, so tooltip `damage` excludes it.
- Stored as data only, NOT applied: `damageMin/Max` (per-hit design range), `minRange`, `guard`, `bonusArmor` (design 7.3). `minRange` and the thrust arc of the spear are the open rest of slice 1b, the guard is slice 1c.
- Drops (server only, `src/server/WeaponLoot.luau`): Goblin and Kobold drop goblin weapons, Bandit drops bandit and human weapons, Skeleton drops undead weapons, OrcRaider, DwarfOutlaw and ElfRogue drop orc, dwarf and elf weapons, 6 % per kill (bosses always; these are the Normal-rank base chances; higher enemy ranks scale them, see ENEMY-RANKS-DESIGN.md); chests carry one weapon group (weight 14 of 166, about 8.4 %, placeholder) and one armor group (weight 8 of 166, `src/server/ArmorLoot.luau`). An enemy that drops no weapon rolls 5 % for one armor piece. Separately, Bandit (20 %) and Goblin (10 %) drop one Bandage (`src/server/SupplyLoot.luau`), also in chests (Bandage row, weight 14 of 166, 1 to 2). In a realm place enemies also drop, and chests favour, the weapons of that realm's people (section Loot by place). Elf, dwarf and orc weapons drop from their figure enemies in every place that has them, and from the other enemies **only in their own realm**; chests can give all 52 rows wherever there are chests. The class weights hold inside one pool: a goblin pool is dagger 5, spear 3, hammer 2, sword 6 (sum 16), so each of the two goblin swords is 6/16/2 = 18.75 % of a goblin drop, and SwordUndeadGrave is 6/16 = 37.5 % of an undead drop. Inside the chest group, without a realm, the class weights are sword 6, dagger 5, spear 3, hammer 2, axe 2 (sum 18), each split evenly over the rows of the class: about 3.33 % per sword, 2.78 % per axe, 2.08 % per spear, 1.39 % per hammer, 1.26 % per dagger. The axe weight is low because only four axes share it. Weapons are plain definitions in inventory, loot and bags; rarity, damage roll and condition exist only as derived session instances (next section).
- Hotbar: keys 1 and 2 draw the worn weapons, key 3 the worn tool (docs/INVENTORY-DESIGN.md, "Weapon and tool slots, slice B"). A weapon in the grid cannot be drawn; found weapons stay in the grid until they are worn. NOT verified in Studio.
- Bows and crossbows never drop (`WeaponLoot.validate` rejects both); only the Studio-only test kit grants them (docs/RANGED-ANIMATION.md section 9).

## Reach, cooldown and damage

In effect for player melee swings since slice 1b (part). `src/shared/Eldoria/WeaponStats.luau` (pure) turns a row into the item fields `weaponRange`, `weaponCooldown` and `Damage`; ItemData injects it into `WeaponDefs.toItem`. **The values are still placeholders** (`statsStatus` unchanged) and the balance is **UNVERIFIED in Studio**, above all the feel of the 0.45 s daggers and the 11-stud spears.

| Class | Reach (studs) | Cooldown (s) | Class index | DPS against a sword of the same quality | Knockback of enemies (studs) |
| --- | --- | --- | --- | --- | --- |
| Dagger | 7 | 0.45 | 0.825 | +6.7 to +14.3 % | 1.5 |
| Sword | 9 | 0.60 | 1 | 0 | 2 |
| Axe | 9 | 0.70 | 1.167 | 0 to +1.8 % | 2.5 |
| Hammer | 9.5 | 0.95 | 1.583 | -1.8 to +1.1 % | 4 |
| Spear | 11 | 0.85 | 1.275 | -11.8 to -9.2 % | 2, thrown 3 |

- Knockback goes by the `weaponType`, not by the row (`src/server/KnockbackRules.luau`, [ENEMY-AI](ENEMY-AI.md#knockback)); a hand-made tool with a weapon type, such as StoneAxe, pushes like its class. Not run in Studio.
- The spread inside a class comes from rounding the damage to an integer; a test keeps all 52 rows within 15 %.
- Reach is clamped to 3..12 studs and the cooldown to 0.35..1.2 s; missing or non-finite values become 9 and 0.6. No current row is clamped. Hand-made tools (IronSword, OldSword, WoodenSword, StoneAxe, pickaxe, ElderStaff) carry neither field and keep 9 studs and 0.6 s.
- **Server:** `SurvivorCoreAdapter.weaponFields` registers the item fields; `Combat.onMeleeSwing` checks the reach and sets `now + cooldown` of the weapon that swung as the earliest next swing. Changing the weapon neither shortens nor lengthens that wait, a swing without a hit counts too, and a respawn keeps it. The remote `CombatSwing` carries no value.
- **Bows keep their own timer** (`lastShot`): a swing does not delay the next shot, nor a shot the next swing, as before. This deviates from design 7.4 row 3 (shared table) on purpose: a bow swing must not start the melee cooldown (`CombatBowGateCases`).
- **Client:** `EldoriaCombat` passes the same `weaponCooldown` to the send gate (docs/MELEE-ANIMATION.md, Cooldown rules). The client does not use the reach at all.
- **Enemies** holding these weapons keep their own damage, reach and timing.

## Loot by place

All numbers are **placeholders** until playtests and live only in `src/server/WeaponLoot.luau` (never replicated). `PlaceConfig.weaponPeopleOf(game.PlaceId)` names the people of the place: Humans human, Elves elf, Dwarves dwarf, Orcs orc, everywhere else none.

**Enemies.** Whether a weapon drops does not depend on the place (6 % per kill for a Normal enemy, scaled by rank, see ENEMY-RANKS-DESIGN.md; bosses always). One extra random number, `uPeople`, then picks whose weapon it is, in this order:

| Enemy | In a realm | Outside the realms (Greenvale) |
| --- | --- | --- |
| Goblin, Kobold | 0 to 0.35 realm people; rest goblin | goblin |
| Skeleton | 0 to 0.35 realm people; rest undead | undead |
| Bandit | 0 to 0.35 realm people; 0.35 to 0.75 human; rest bandit | 0 to 0.4 human; rest bandit |
| OrcRaider, DwarfOutlaw, ElfRogue | 0 to 0.35 realm people; rest orc, dwarf, elf | orc, dwarf, elf |

Each band includes its lower and excludes its upper edge. Bandits in the human realm are therefore 75 % human and 25 % bandit; in the elf, dwarf and orc realms 35 % local, 40 % human and 25 % bandit. An unusable `uPeople` or a people without rows falls back to the enemy's own people. The class weights sum to 18 only for peoples with all five classes (human, dwarf, orc); elf, goblin and undead have no axe (16), bandit has neither sword nor axe (10).

**Chests.** The chest table is the same everywhere (13 entries, total 166, weapon group 14, armor group 8). In a realm each row of the realm people counts 4 times inside its class; the class shares (5/3/2/6/2 of 18) do not move.

| Place | Chests | Own-people share of chest weapons (without the boost) | Rows in the pools of the enemies other than the figures |
| --- | --- | --- | --- |
| Humans | all 52 rows | 50.4 % (20.6 %) | 28: goblin, bandit, undead, human |
| Elves | all 52 rows | 37.5 % (13.9 %) | 35: the same 28 and elf |
| Dwarves | all 52 rows | 47.3 % (18.8 %) | 37: the same 28 and dwarf |
| Orcs | all 52 rows | 40.0 % (16.1 %) | 36: the same 28 and orc |
| Greenvale (sandbox) | all 52 rows, no favourite | - | 28: goblin, bandit, undead, human |
| Hub | no chests | - | no enemies |

Without the figures, the enemy pools of all places together cover all 52 rows, 24 of them (7 elf, 9 dwarf, 8 orc) only through enemies of their own realm. With the figures that the default camps of a realm mix in, the pools hold 43 rows in the Humans and Elves realms, 45 in the Dwarves realm and 52 in the Orcs realm; Greenvale, which spawns all three figures, holds 52.

These are statements about the **pools**, proven by Lune tests. Which enemies a realm really has depends on its Studio camps (`RealmEnemies.roster` over the camp markers): reach in the running game is **UNVERIFIED**.

Houses: a chest in a house is a Studio marker tagged `LootContainer`, and uses the same table and realm people as every other chest of the place. Kinds per marker (for example an armoury with more weapons) are a follow-up and do not exist yet.

## Instances (session only)

`src/server/WeaponInstances.luau` (pure, `ItemRules` and the rows injected) keeps a server-side record `{ uid, itemId, rarity, damageRoll, condition, rev, schemaVersion }` for every owned unit of the 52 `WeaponDefs` items and of the shields (section Shields). Legacy tools (IronSword, OldSword, WoodenSword, StoneAxe, pickaxe, staff) and the bow have none. Saves are off: "forever" means the session, including every place change.

- **Rarity:** ordinary weights Common 60, Uncommon 25, Rare 11, Epic 3.5, Legendary 0. The table is checked at start; a bad one disables the whole layer (warning, definition damage) and never reaches `ItemRules.rollRarity`. If the roller still returned Legendary: one reroll, then Epic.
- **Damage:** `damageRoll` is an integer in [round(0.85 D), round(1.15 D)], D = `ItemData.Damage` (with the class index already in it, so it is applied once); the row fields `damageMin/Max` are not used. Effective damage = `max(1, round(scaledStat(damageRoll, rarity) * effectiveStatMult(condition)))`.
- **Records, not derivation:** a record is rolled once, from a random server salt and a running number per player (uid `wi-<UserId>-<itemId>-<n>`; the salt never leaves the server). Per player the store keeps three places: **held** (the inventory), **stash** (settlement chest, extraction stash, travelling stash) and **loose** (left the inventory in this place: dropped, died; at most 64, oldest out first). When fewer units are held the worst records go to loose (broken first, then lowest rarity and roll); when more are held they come back from loose, newest first, so drop and retake cannot reroll and wear stays.
- **New finds:** chests, pickups, enemy loot, crafting and quest rewards roll a new record (`Port.newFind`), even while a dropped one lies in loose. Pickups of ordinary bags, rollbacks and refunds take from loose first. A weapon picked up by another player rolls anew for them, except a **thrown spear**: its record goes along (next line).
- **Thrown spears keep their state:** after a throw exactly the record of that spear moves from the loose list of the thrower into its ground bag (`store.takeThrown`, `GroundBagService:attachRecord`). Whoever picks the spear up, the thrower or another player, gets that record (`store.adopt`): rarity, damage roll and durability. It moves once; a refused pickup (full inventory) leaves it in the bag; it ends with the bag (300 s, eviction, server end) and stays there when the thrower leaves. A raising pickup drops it rather than doubling it. A spear beyond the record cap has none, so its bag carries none and the finder gets a fresh roll.
- **Stash and travel:** depositing, extracting and the departure packing move records into the stash (`Port.stashDeposit` for the chest, `Port.stashRemove` for the extraction stash); taking out of the chest or the arrival delivery brings the newest ones back (`Port.stashGrant`). Between places they travel as rarity, damage roll and durability (ADR 0024). A record that was on its way when the class index was introduced may hold a roll outside the new range of its weapon (a hammer rolled 14 to 18, now 21 to 29): it is dropped on arrival and the unit rolls a new record, rarity and durability included. Swords are not affected.
- **Wear:** each landed melee hit wears the record that swung by `ItemRules.WEAR.hit`; the hit of a thrown spear (source `throw`) wears the record that was thrown by the same amount, once, although it already lies in the ground bag. After somebody has picked that spear up, no earlier swing or throw can wear it. Broken (durability 0) halves the damage; the weapon is never destroyed; a repair kit restores it (section Repair). The owner is told once at 25 % and once when it breaks. Harvest tools and legacy tools do not wear.
- **Bound to a cell:** weapons do not stack (`maxStack` 1), so every weapon cell of the grid is one unit, and the store binds one held record to each stack id. A binding stays while its stack and its record are there (move, rotate, sync). A new cell takes a free record, best first in string order of the ids. **This is not a durable identity:** the binding ends with the stack, is never saved and does not travel; a reload (`Port.replace`) gives every stack a new id and binds anew. A durable owned-item identity needs #12.
- **Which record leaves:** dropping a chosen cell (`Port.dropStack`) and throwing the worn spear in the hand (`Port.dropWorn`, docs/RANGED-ANIMATION.md section 13, Studio only) are the pinned removals, both through `releaseStack`: exactly that record goes to loose (a thrown one from there into its bag), and only when the removal succeeded. A throw names its record like a melee hit, through `swing` with the stack id of the held piece. An error in the records afterwards is only reported, so the dropped item is not lost. Every other removal (craft, deposit, extraction, death, rollback) still takes the **worst** record, while the grid takes the cell with the highest stack id; then the cells are bound again. A surviving cell can therefore show another rarity after such a step; no record is lost by it.
- **Which record returns:** retaking takes the newest loose record of the itemId, because an ordinary bag stores counts only (a thrown spear has its own record, see above). With one loose record a drop and retake gives the same weapon back (on a new stack id); after several drops the first bag picked up may give another one of them.
- **Record in use:** a hit uses the record of the worn piece the Tool names (its `InstanceId`), never another one; without a record the definition damage. "Best" (unbroken first, then rarity, `damageRoll`, earlier roll) only orders the records of the backpack.
- **Notice:** a new weapon and one coming out of the stash is named with rarity, damage and durability ("Rare Dagger, damage 21, 78/102"). The inventory grid and the hotbar show rarity and wear, other panels the rarity only, see "Weapon condition".
- **Cap:** 64 weapon records per player (held plus stash) for new rolls; it never removes a record. Shields have their own budget (section Shields). Units beyond it use the definition damage. While there are such units, the record of a dropped cell can move to a cell that had none. Weapon records arriving from another place may reach 128.
- **Combat:** the server installs the resolver through `SurvivorCorePort.setWeaponResolver` into `Combat.setWeaponResolver`. The resolver changes only the damage; range and cooldown come from the definition. A missing, throwing or out-of-range result (outside 1..10000) keeps the definition damage.
- **Tool attribute `Rarity`:** display only, set when the Tool is made; it is the rarity of exactly that piece. The resolver never reads it.

Limits: the choice of a cell matters only for dropping; crafting, and depositing work per itemId. Records do not follow an ordinary ground bag to another player (only that of a thrown spear does): who picks it up gets a fresh roll, and the old records stay with the previous owner's loose list. No persistence, affixes, Rare+ names or visual states. The generator is a game roll, not cryptography.

### Shields

Status: code and Lune tests; **UNVERIFIED in Studio**. A shield uses the weapon records above, not a second system: `src/shared/Eldoria/ShieldDefs.luau` holds one row per shield (today only `WoodenShield`), and the server gives the store the 52 weapon rows plus these. The shield rows are not in `WeaponDefs.rows`, so weapon loot, melee stats and the weapon counts are unchanged.

- **Rarity and durability:** the ordinary weights of the weapons (Common to Epic); maximum = `baseDurability` x the rarity factor of `ItemRules` (Common 100, Uncommon 130, Rare 170, Epic 220). The base 100 and the `baseValue` 20 are **placeholders** (`statsStatus`). Rarity changes only the durability; armor and block rules are the same for every rarity.
- **No damage:** a shield row has no `damage`. The record carries the fixed `damageRoll` 1 (the travel record needs one), notice and tooltip payload name no damage, and the `WeaponCondition` message, whose format is unchanged, says 0.
- **When a record is made:** with the unit, like a weapon (craft, chest, armor drop), not at equipping.
- **Wear:** every successful block of a hit with damage costs `ItemRules.WEAR.blocked` = 2, whatever the damage. A block that breaks the guard costs the same, because `Movement.tryBlock` does not tell the two apart. Dodged, unblocked and zero-damage hits do not wear, and neither does the armor of the shield. A failure while wearing or telling the owner never turns the block into damage.
- **Broken (0):** the block that breaks the shield still counts; from then on the server lowers it and refuses to raise it. It stays an item, still gives its armor and can be worn. The owner is told once at 25 % ("Your shield is almost broken") and once at 0 ("Your shield broke").
- **Worn shield:** it lies outside the grid, so only the projection that `EldoriaServer` gives the store adds it (never `Port.projection`). Equipping keeps the instance id, so the record stays bound and nothing is reset. While a shield is worn, no removal takes its record; the other removals take the worst of the rest, and between shields of one rarity the more worn one counts as worse.
- **Worn weapons** (slots `weapon1`, `weapon2`) follow the same rules: the record stays bound to the instance id and is never taken by another removal. A swing uses and wears the record of the worn weapon, not the best one in the backpack; a worn weapon without a record uses the definition damage. The Tool carries the instance id, so the same item in both slots uses two records. The repair kit also finds worn weapons.
- **Journey:** `Port.stashWorn` (hub) and `Port.detachWorn` (run) stash exactly the records of the worn pieces; chest, extraction, travel and hardcore death then follow the rules of the weapons.
- **Budget:** shields have their own limit, `MAX_SHIELD_RECORDS` = 32: 7 in the grid, 1 worn and 20 in the settlement chest, plus a margin. It holds once for new rolls (held plus stash), once for loose records and once for arriving ones; the travel record reserves the same 32 beside its 128 weapons (`TransitRecord.MAX_SHIELDS`). Weapons and shields never take room from each other.
- **Without a record** (beyond that budget, or with the layer disabled) a shield blocks as before and never wears.
- **Display:** like weapons, with `ShieldDefs.isConditioned` as the one question of all panels. The equipment panel shows rarity rings and wear bar of the worn piece by its instance id. In the crafting panel the result shows "?", because crafting rolls the rarity; this stays. Settlement chest panel: a row speaks only about the carried shields, by their stack ids (section "Weapon condition"), so a worn one does not matter.
- **Hardcore death:** the worn shield drops with the rest and its record goes to loose like those of the weapons, so picking the bag up again brings the same shield back. In normal mode it stays worn with its record.

### Repair

Status: code and Lune tests; **UNVERIFIED in Studio**. The consumable `RepairKit` (stack 5, crafted by hand from 2 Wood and 1 IronOre, all **placeholders**; a new shield costs 6 Wood) is used like food: right-click or the Use button of the inventory grid sends the existing `UseItemRequest`. There is no new UI.

- **Effect:** one kit restores `min(missing, ceil(max / 2))` durability (`ItemRules.repairQuote`, method `kit`), at once, and never health. A broken item works again; a worn shield stays worn with the same instance id.
- **Target:** chosen by the server, because the request names only the kit: the damaged item with the lowest durability **share** among all weapons in the inventory (also a broken duplicate that the best record hides) and the **worn** shield. Equal shares: weapon before shield, then item id, then the earlier roll. A carried shield has to be put on first. Items in the chest or stash and dropped ones are not repairable.
- **Refused, kit kept:** dead (silent), leaving a run or travelling, while rolling, recovering, blocking or with a broken guard, and when nothing is damaged ("Nothing to repair.").
- **Order:** `WeaponInstances.repair` is the only caller of `ItemRules.applyRepair`. It computes the repair on a copy, removes exactly one kit and only then assigns the new condition, without yielding; a failed removal changes nothing. `src/server/RepairService.luau` holds the player checks and the one notice ("Repaired Wooden Shield (+50 durability)").
- **No gold repair:** the rule exists, but there is no wallet, so nothing calls it.
- **Open owner decisions:** the recipe and stack size, whether a kit may be used instantly in combat (today yes, except in the states above), the automatic choice of the target, and gold repair.

### Tooltip payload (contract for issue #93)

The server BindableFunction `EldoriaGetWeaponTooltip` in ServerStorage, invoked with `(player, itemId)`, returns the record of the worn piece, else the best one of the backpack, as a plain table, or nil (not owned, not a `WeaponDefs` or `ShieldDefs` item, beyond the cap); a shield has no damage fields and no `hands`, `people` or `lengthStuds`. This tooltip payload has no remote; issue #93 decides its transport. Only rarity and durability already reach the owning client, see "Weapon condition" below.

| Field | Meaning |
| --- | --- |
| `uid`, `itemId`, `name` | instance id, definition id, definition name |
| `rarity` | Common, Uncommon, Rare or Epic |
| `weaponType`, `hands`, `people`, `lengthStuds` | from the definition row |
| `damage` | effective damage per hit, with rarity and condition |
| `damageRoll`, `damageMin`, `damageMax` | the roll and its interim range, **before** rarity and condition |
| `durability`, `maxDurability`, `broken` | condition |
| `value` | `ItemRules.value(baseValue, condition)` |
| `statsStatus` | `placeholder-playtest-pending` |

### Weapon condition (server to owner, display only)

The RemoteEvent `WeaponCondition` (created by `EldoriaServer`, right after `InventoryCommand`) sends each player the rarity, durability and effective damage of the own **held** weapons, per itemId and per stack id (grid and worn). It is display data (issue #93) for the inventory grid, the hotbar, the loot window, the character sheet and the settlement chest panel, see "Display" below, and the stats view beside the inventory uses the damage; there is no client-to-server message, and nothing is saved.

The two damage numbers differ on purpose for now: the hotbar tooltip (`UiKit`) shows the definition damage `ItemData.Damage`, while the stats view shows the rolled damage from this message (rarity and wear applied, then the race `DamageMult`).

`{ t = "weaponCondition", rev, items = { [itemId] = { { rarity, durability, maxDurability, broken, damage }, ... } }, stacks = { [stackId] = { rarity, durability, maxDurability, broken, damage } } }`

- **Content:** `WeaponInstances.conditionsFor(player)`: copies, best first (the best-record order above, equals by the earlier roll). Stash and loose records are not included; `damage` is the server's integer `resolve().damage` (rarity and wear applied, without the race `DamageMult`); uid, serial and roll are never sent.
- **`stacks`:** `WeaponInstances.stacksFor(player)`: the record bound to each grid stack id of the `InventoryCommand` snapshot and to each worn piece. A weapon stack without a record is missing. The field was added later: a message without it is valid and means "not known per stack" (an empty table does not).
- **Limits:** at most 64 `stacks` with ids of 1 to 64 characters, counted apart from the lists; at most 64 entries per item and in total. The server cuts best first (unbroken, then rarity), so a player with more weapons gets a shorter list. `WeaponConditionProtocol.validate` on the client rejects a whole message with a bad type, number, rarity (only Common to Epic), size or an unknown field.
- **When:** every inventory sync and every landed hit marks the player dirty (`WeaponConditionOutbox`); at most one send per 0.5 s with the state at that moment, and none when nothing changed. A change of the stack ids alone (drop and retake) is a change. The store also marks the player whenever a binding changes. A list that becomes empty is sent once as an empty update. A failed send is retried three times (after 1, 2 and 4 s), then again at the next change.
- **Client:** `WeaponConditionClient.get(itemId)` returns copies of the newest list; an older or repeated `rev` is ignored and each update replaces everything. `getStack(stackId)` returns a copy of the entry of one stack (or nil) and whether the server sends stacks at all. `onChanged(fn)` calls `fn` after every accepted update and returns a disconnect function; it can be used before the remote exists, and a failing listener does not stop the others.

**Per stack only on the grid.** `items` is per itemId: never map entry i to stack i, and the list can be shorter than the number of units. The grid uses `stacks`. The inventory list of the settlement chest panel gets the stack ids of its rows from the server. The hotbar, the character sheet and the stats view use `stacks` too, with the id of the worn piece. The loot window and chest rows have no stack id of the player; there only a statement that holds for every unit is correct.

**Display** (pure rules in `WeaponConditionView`; Lune only, Studio rendering is UNVERIFIED):

- **Grid, rarity:** each weapon cell shows the rarity of its own record. A rolled weapon or shield (`ShieldDefs.isConditioned`) without a record gets the neutral look (neutral rings and a "?"), never the rarity of its definition: that would be a guess. Items that are not rolled (legacy IronSword, resources) keep the rarity of their definition.
- **Grid, wear:** a bar at the bottom of every weapon cell with a record.
- **Grid, info line:** rarity and condition of the selected cell ("Common, Condition 20/100 (worn)").
- **Grid with a server that sends no `stacks`:** the former rule per itemId. The border names a rarity only when there are as many records as units and all share one rarity; the bar needs exactly one unit and one record; the info line gives the rarity counts ("Rare x1, Common x2").
- **Hotbar:** rarity border and wear bar of exactly the worn piece in the slot, by its stack id; the tooltip says "Rare, 20/100 (worn)". A rolled weapon without a record shows the "?" in the slot and names no rarity in the tooltip.
- **How long the "?" stays:** a freshly picked-up weapon shows it for at least 0.5 s, until its record arrives; likewise before the display modules have loaded. It can be **permanent**: for units beyond the record cap, or when the instance layer is disabled (see "Instances").
- **Character sheet, main hand** (`EldoriaCharacterSheet`): the rarity of the piece in the hand, by the `InstanceId` of its Tool; "?" without a record.
- **Chest panel, inventory list** (`EldoriaSettlement`): one row per itemId. The server adds the sorted `stackIds` of the carried rolled items (`SettlementSession.view`, at most 64 per item); the row names the rarity that the records of all these stacks share (`WeaponConditionView.resolveStacks`), and stays "?" when they disagree or one has no record. Without `stackIds` it follows the rule per itemId.
- **Loot window, "Your inventory"** (`EldoriaLootPanel`): the rule of the grid (`WeaponConditionView.resolve`), with the units of the itemId shown there. The loot window gets the answer from the grid and has no listener of its own. After a take or a deposit a rolled weapon shows "?" until the records arrive.
- **Always "?" for a rolled weapon:** the contents of a loot container and the chest rows, because the message covers held weapons only; and crafting ingredients and results (no recipe uses a rolled weapon today).
- **No wear bars** in the sheet, the loot window, the chest panel and the crafting panel: only grid, hotbar and the equipment panel (worn shield) draw them.
- **Not checked:** labels in the world (pickups, billboards) that are made outside `src/client`.
- **Tiers:** new from 90 %, worn up to 25 % (the share of the owner warning), used between, broken from the flag. The thresholds are **placeholders** until playtests.
- **Delay:** the condition travels separately and at most every 0.5 s, so it can lag the inventory snapshot by 0.5 s or more. Because stack ids are not used again, a new cell shows the "?" meanwhile and never the data of another one; after a removal that is not a drop a surviving cell can briefly show its former record.

## Visuals and precedence

Approved Studio template > code mesh (`CodeWeaponMeshes` + `WeaponDefs.codeMeshEntry`) > prototype. Until a `meshId` exists the prototype builds are used (spear, hammer, dagger have simple parts, all grips come from `WeaponGrips`). Swords and axes use inline prototypes of `makeToolInstance`: the player's meshless sword is always the same fixed 5.1-stud build (`WeaponDefs.swordPrototype(nil)`, including a player-held SwordGoblinRusty) and every axe the same 2.7-stud build, so the player prototype length does **not** match the models (e.g. arming sword 3.7, dwarf short sword 2.9, cleaver 4.471). Enemy prototype swords scale to the row length (`WeaponDefs.swordPrototype(row.lengthStuds)`, clamped to 1.0 .. 5.1).

Per-item grip roll: `WeaponGrips.byItem` includes `AxeOrcCleaver = { gripRollDeg = 180 }`, because the cleaver model has its edge on +Y while the hatchet edge is on -Y (the forward edge) and needs none. Animation aliases: `MeleeAnimations.itemAnimationType` (empty). Six models (the four axes and two bandit daggers) have a grip off the mesh centre line: `gripPosY` (hatchet +0.171, cleaver -0.173, war axe +0.113, bearded axe +0.236 studs; also DaggerBandit +0.039 and DaggerBanditShort +0.005) goes through `codeMeshEntry` into `Tool.Grip`; it does not affect prototypes. All grip offsets and the edge direction are predictions from the model specs.

Later additions, **look unverified until seen in Studio** (no damage, range or reach changes):

- `HammerHumanWarhammer` and `SpearHalberd` also have `gripRollDeg = 180` in `WeaponGrips.byItem`.
- Figure enemies hold spears level: `WeaponGrips.figureLook` (pitch -100, `gripPosZ` 1.0), applied in `attachFigureWeapon` only.
- Factory enemies hold daggers, `SwordGoblinRusty`, `SwordUndeadGrave`, `HammerGoblinClubhammer`, `HammerBanditMace` and
  `HammerUndeadGravemaul` at pitch -25 (rest elevation 25): `WeaponGrips.enemyLook`, applied in `attachEnemyWeapon` only.
- Player grips are not affected by either NPC hold.

## Enemy weapons (T8)

Humanoid enemies and the two giants (ForestGuardian, StoneCreature) built by `CreatureFactory` hold the visual of a weapon item, in every place that spawns them; on the humanoids it replaces the built-in part weapon. `src/server/EnemyWeapons.luau` (pure) holds the mapping; `attachEnemyWeapon` in `EldoriaServer` builds the parts and joins them to the weapon arm, or to the body of a giant.

| Enemy | Weapon items (one per enemy, chosen by the rounded spawn position; an id listed twice is twice as likely) | Hands |
| --- | --- | --- |
| Goblin | DaggerGoblin (x2), SpearGoblin, SwordGoblinRusty, DaggerGoblinHook | 1 |
| Kobold | HammerGoblinClubhammer or DaggerGoblinShiv | 1 |
| Bandit | DaggerBandit (x2), SpearBandit, DaggerBanditShort | 1 |
| Skeleton | SwordUndeadGrave (x2), DaggerUndead, SpearWraith | 1 |
| FireImp | DaggerGoblinShiv | 1 |
| ForestGuardian | HammerElfOakmace | 1 |
| StoneCreature | HammerDwarfGreathammer | 2 (it has no shield) |
| Bandit Captain (boss) | HammerBanditMace | 1 |
| Goblin Warlord (boss) | SpearGoblin | 1 |
| Grave Knight (boss) | HammerUndeadGravemaul | 2, the shield is removed |

- **Variety:** enemies of one kind hold different weapons, deterministically per spawn (the same spawn always holds the same weapon). The order of the lists in `EnemyWeapons.BY_TEMPLATE` is pinned by `tests/shared/EnemyWeaponsCases.luau`: the authored Greenvale spawns each get a different weapon (goblins: hook dagger, spear, rusty sword, dagger; kobolds: clubhammer, shiv; bandits: short dagger, dagger, spear; skeletons: grave sword, wraith spear, undead dagger). A random camp of the realm places can repeat a weapon, the hash cannot guarantee mixed camps.
- **Giants:** ForestGuardian and StoneCreature have no arm joint. The grip sits at the centre of the right `Claw` ball (2.4, 0.2, -2.3) or the right `Arm` ball (1.25, 0.2, 0), root-relative (`EnemyWeapons.HAND_BY_TEMPLATE`), and the Handle is welded to `Body`: no arm swing, only the body lunge, and `WeaponSwing` stays unset. The weapons are not scaled: the 3.1-stud mace looks small on the 7.2-stud torso of the ForestGuardian, and its `Claw` ball floats visibly in front of the arm, so the weapon does too. A decision on scale or placement needs a look in Studio.
- **Where the three spawn:** FireImp, ForestGuardian and StoneCreature come only from the authored Greenvale `spawnDefs`; the realm rosters (`RealmEnemies`) still do not spawn them.
- **No bows:** enemies hold no bow. There are no bow rows in `WeaponDefs`, bows and ranged weapons are blocked (`docs/RANGED-ANIMATION.md` SC-03, #12) and enemies have no ranged attack, so a held bow that never shoots would mislead.
- The visual follows the player precedence (approved template, code mesh, prototype) and the same grip data, except for the NPC holds listed above. Every `WeaponDefs` item has an uploaded `meshId` (23 of them the toy-style meshes of 2026-12-27/28, the others 2026-12-23 and 2026-12-25), so the server is meant to use the code mesh (loading these ids is UNVERIFIED); prototype parts remain only as the fallback when the mesh cannot be loaded. Colour, grip, scale in hand and edge direction of the uploaded meshes are UNVERIFIED in Studio (only the mesh sizes were read there). An enemy that spawns before the mesh preload has finished keeps the prototype until it dies.
- The parts sit in the folder `HeldWeapon` of the enemy model. The Handle is joined to the right arm by the Motor6D `WeaponWrist` (`C0` = the fist, `C1` = the weapon grip), so the weapon follows the body and arm animation, turns about the fist and disappears with the model. A model without the `WeaponArm` joint (the giants) gets a weld to `Body`. They are massless and take no part in collision, touch or queries. There is no Tool and no item attribute, so nothing can be picked up.
- An unknown enemy or boss name, a missing row or a failed build keeps the built-in part weapon (the giants have none and stay empty-handed). Approved creature templates are not changed.
- **Arm swing:** the enemy (except the giants) swings the weapon arm in an attack. The model attribute `WeaponSwing` selects the movement (`EnemyWeapons.swingStyle`): `thrust` for spears, `swing` for everything else. The Grave Knight swings the two-handed maul with the right arm only. Angles and timing: `docs/CREATURE-DESIGN.md`, Weapon arm swing.
- **Look only:** enemy damage, reach and attack timing are unchanged, and no weapon stats apply to enemies. Drops are unchanged too: the dropped weapon is rolled separately and may differ from the held one. A FireImp now has the weapon arm swing, so its hits can play the weapon clash sound (EldoriaAudio, `WeaponSwing` attribute).
- **Not verified in Studio:** the hand placement, weapon size and look on ForestGuardian and StoneCreature, the FireImp with its shiv and its swing, the grip alignment in the hanging fist, the look of the arm swing and the lunge, the sizes (the enemy prototype sword now follows its row length, the player's stays 5.1 studs, the spears 4.8) and clearance of the long weapons to the ground and body during the swing. Clearance only improves, by hand calculation (a goblin fist is about 2.4 studs up at the level strike); the enemy arm swing elevation is length independent (`EnemyArmSwingCases`).

## Toy-style meshes (2026-12-28)

23 `WeaponDefs` rows and 5 `CodeWeaponMeshes` entries use the redrawn toy-style meshes; ids and wired status per mesh: `assets/catalog/roblox-weapon-toy-ids.md`. Wired in code, **not walk-tested**; grip, scale in hand and string position are computed from the specs, not seen in the game.

- `WeaponDefs`: 9 swords (all but SwordElfLeafBlade), 4 bandit daggers, HammerBanditMace, 7 spears (all but SpearHalberd), AxeDwarfBearded, AxeHumanHatchet. Bows and crossbows: Shortbow, BowElfYew, BowOrcHorn, HuntingCrossbow, CrossbowDwarfHeavy.
- Redrawn mesh exists but is not wired, because its size fails an offline clearance test: AxeOrcCleaver, AxeOrcWar, SpearHalberd, SwordElfLeafBlade (numbers in the catalog file).
- Still on the old look: these four, IronSword (its toy mesh is uploaded but not wired), 18 daggers, 7 hammers, all staffs, shields, arrows and the bolt.
- Item icons and `assetKey` still belong to the older models.

## How to add the asset id after the upload

1. Upload the **vertex-colour FBX** (`<id>.fbx`), not the `-textured.fbx`: the code-mesh path sets no `SurfaceAppearance`, so a textured-only mesh would look uncoloured. For the textured FBX use an Approved Studio template instead. Uploads are permanent and need the owner's own import.
2. Import scale: 1/28 at import or raw 28x; both sizes are accepted (`expectedMeshSizeAlt`); a mixed size is rejected and the weapon stays on the prototype.
3. In `WeaponDefs.luau` set `meshId = "rbxassetid://<digits>"` on that row. `codeMeshEntry` then provides size, expected mesh size, `gripOffsetStuds` and `gripPosY`; the server merges it at start. Run `lune run tests/run.luau`.
4. Check in a disposable Studio place: scale, grip, edge direction, collision. Record the asset id with provenance in the asset catalog.

## SYNC: models, arsenal ids and items

"Model / spec" is the file `assets/specs/<id>.json` on the named branch (none of these branches is merged). Arsenal ids are those of `docs/WEAPON-ARSENAL.md` on `feat/weapon-export`. Update the status here when a `meshId` is entered.

| Model / spec (branch) | Arsenal id | Item id | Status |
| --- | --- | --- | --- |
| `eldoria-weapon-hatchet-v3` (`feat/weapon-export`) | H08 | AxeHumanHatchet | code mesh `rbxassetid://82283571916480` (`WeaponDefs.luau`) of `eldoria-weapon-toy-human-hatchet-v1`; the model on the left (`97240490765732`) is superseded |
| `eldoria-weapon-cleaver-v3` (`feat/weapon-export`) | O08 (id not in the spec) | AxeOrcCleaver | uploaded: code mesh `rbxassetid://125281566682909` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-bandit-v1` (`claude/model-dagger-8f252a`) | B11 | DaggerBandit | code mesh `rbxassetid://87320044679011` (`WeaponDefs.luau`) of `eldoria-weapon-toy-bandit-dagger-v1`; the model on the left (`113444349209013`) is superseded |
| `eldoria-weapon-dagger-bandit-boot-v1` (`claude/model-dagger-8f252a`) | B05 | DaggerBanditBoot | code mesh `rbxassetid://130868081452247` (`WeaponDefs.luau`) of `eldoria-weapon-toy-bandit-dagger-boot-v1`; the model on the left (`138454455223057`) is superseded |
| `eldoria-weapon-dagger-bandit-short-v1` (`claude/model-dagger-8f252a`) | B12 | DaggerBanditShort | code mesh `rbxassetid://117488722548547` (`WeaponDefs.luau`) of `eldoria-weapon-toy-bandit-dagger-short-v1`; the model on the left (`70617290009443`) is superseded |
| `eldoria-weapon-dagger-bandit-stiletto-v1` (`claude/model-dagger-8f252a`) | B04 | DaggerBanditStiletto | code mesh `rbxassetid://83309734517784` (`WeaponDefs.luau`) of `eldoria-weapon-toy-bandit-dagger-stiletto-v1`; the model on the left (`78858571105033`) is superseded |
| `eldoria-weapon-dagger-dwarf-v1` (`claude/model-dagger-8f252a`) | D05 | DaggerDwarf | uploaded: code mesh `rbxassetid://80198156726567` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-dwarf-chisel-v1` (`claude/model-dagger-8f252a`) | D07 | DaggerDwarfChisel | uploaded: code mesh `rbxassetid://140685607858176` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-dwarf-mining-v1` (`claude/model-dagger-8f252a`) | D06 | DaggerDwarfMining | uploaded: code mesh `rbxassetid://102948741323038` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-elf-v1` (`claude/model-dagger-8f252a`) | E05 | DaggerElf | uploaded: code mesh `rbxassetid://132325437854479` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-elf-stiletto-v1` (`claude/model-dagger-8f252a`) | E07 | DaggerElfStiletto | uploaded: code mesh `rbxassetid://120562878987267` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-elf-thorn-v1` (`claude/model-dagger-8f252a`) | E06 | DaggerElfThorn | uploaded: code mesh `rbxassetid://109138116127092` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-goblin-v1` (`claude/model-dagger-8f252a`) | G05 | DaggerGoblin | uploaded: code mesh `rbxassetid://96535246178157` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-goblin-hook-v1` (`claude/model-dagger-8f252a`) | G04 | DaggerGoblinHook | uploaded: code mesh `rbxassetid://79085659622661` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-goblin-shiv-v1` (`claude/model-dagger-8f252a`) | G03 | DaggerGoblinShiv | uploaded: code mesh `rbxassetid://106016591228223` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-human-v1` (`claude/model-dagger-8f252a`) | H16 | DaggerHuman | uploaded: code mesh `rbxassetid://84728987873542` (`WeaponDefs.luau`) |
| `eldoria-weapon-hunting-dagger-v3` (`feat/weapon-export`) | H05 | DaggerHumanHunting | uploaded: code mesh `rbxassetid://89061487158987` (`WeaponDefs.luau`) |
| `eldoria-weapon-rondel-dagger-v3` (`feat/weapon-export`) | H06 | DaggerHumanRondel | uploaded: code mesh `rbxassetid://140047086278974` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-human-short-v1` (`claude/model-dagger-8f252a`) | H17 | DaggerHumanShort | uploaded: code mesh `rbxassetid://88528816806222` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-human-throwing-v1` (`claude/model-dagger-8f252a`) | H07 | DaggerHumanThrowing | uploaded: code mesh `rbxassetid://131400755611123` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-orc-v1` (`claude/model-dagger-8f252a`) | O06 | DaggerOrc | uploaded: code mesh `rbxassetid://82639017366129` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-orc-bone-v1` (`claude/model-dagger-8f252a`) | O05 | DaggerOrcBone | uploaded: code mesh `rbxassetid://113205441115199` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-tusk-v1` (`claude/model-dagger-8f252a`) | O07 | DaggerTusk | uploaded: code mesh `rbxassetid://75805623230292` (`WeaponDefs.luau`) |
| `eldoria-weapon-dagger-undead-v1` (`claude/model-dagger-8f252a`) | U04 | DaggerUndead | uploaded: code mesh `rbxassetid://90155897362308` (`WeaponDefs.luau`) |
| `eldoria-weapon-hammer-bandit-mace-v1` (`claude/model-hammer-a63811`) | B08 | HammerBanditMace | code mesh `rbxassetid://103332170271677` (`WeaponDefs.luau`) of `eldoria-weapon-toy-bandit-mace-v1`; the model on the left (`76557391247461`) is superseded |
| `eldoria-weapon-hammer-dwarf-greathammer-v1` (`claude/model-hammer-a63811`) | D11 | HammerDwarfGreathammer | uploaded: code mesh `rbxassetid://134182322329606` (`WeaponDefs.luau`) |
| `eldoria-weapon-hammer-elf-oakmace-v1` (`claude/model-hammer-a63811`) | E11 | HammerElfOakmace | uploaded: code mesh `rbxassetid://139268803817264` (`WeaponDefs.luau`) |
| `eldoria-weapon-hammer-goblin-clubhammer-v1` (`claude/model-hammer-a63811`) | G09 | HammerGoblinClubhammer | uploaded: code mesh `rbxassetid://84173325393176` (`WeaponDefs.luau`) |
| `eldoria-weapon-hammer-human-flangedmace-v1` (`claude/model-hammer-a63811`) | H11 | HammerHumanFlangedmace | uploaded: code mesh `rbxassetid://110247298172859` (`WeaponDefs.luau`) |
| `eldoria-weapon-hammer-human-warhammer-v1` (`claude/model-hammer-a63811`) | H12 | HammerHumanWarhammer | uploaded: code mesh `rbxassetid://120626317635649` (`WeaponDefs.luau`) |
| `eldoria-weapon-hammer-orc-maul-v1` (`claude/model-hammer-a63811`) | O12 | HammerOrcMaul | uploaded: code mesh `rbxassetid://110026710425634` (`WeaponDefs.luau`) |
| `eldoria-weapon-hammer-undead-gravemaul-v1` (`claude/model-hammer-a63811`) | U07 | HammerUndeadGravemaul | uploaded: code mesh `rbxassetid://117655431926824` (`WeaponDefs.luau`) |
| `eldoria-weapon-spear-bandit-v1` (`claude/model-spear-68757f`) | B10 | SpearBandit | code mesh `rbxassetid://75115300339500` (`WeaponDefs.luau`) of `eldoria-weapon-toy-bandit-spear-v1`; the model on the left (`130059234091322`) is superseded |
| `eldoria-weapon-spear-dwarf-v1` (`claude/model-spear-68757f`) | none (proposed addition) | SpearDwarf | code mesh `rbxassetid://85551577056076` (`WeaponDefs.luau`) of `eldoria-weapon-toy-dwarf-spear-v2`; the model on the left (`94575508320927`) is superseded |
| `eldoria-weapon-spear-elf-v1` (`claude/model-spear-68757f`) | E13 | SpearElf | code mesh `rbxassetid://113604223448285` (`WeaponDefs.luau`) of `eldoria-weapon-toy-elf-spear-v2`; the model on the left (`74567974019764`) is superseded |
| `eldoria-weapon-spear-goblin-v1` (`claude/model-spear-68757f`) | G10 | SpearGoblin | code mesh `rbxassetid://87515535951946` (`WeaponDefs.luau`) of `eldoria-weapon-toy-goblin-bone-spear-v2`; the model on the left (`109352758757285`) is superseded |
| `eldoria-weapon-spear-halberd-v1` (`claude/model-spear-68757f`) | D13 | SpearHalberd | uploaded: code mesh `rbxassetid://135799784894921` (`WeaponDefs.luau`) |
| `eldoria-weapon-spear-human-v1` (`claude/model-spear-68757f`) | H13 | SpearHuman | code mesh `rbxassetid://134042512999666` (`WeaponDefs.luau`) of `eldoria-weapon-toy-human-spear-v2`; the model on the left (`84420358714065`) is superseded |
| `eldoria-weapon-spear-orc-v1` (`claude/model-spear-68757f`) | O13 | SpearOrc | code mesh `rbxassetid://103472668227896` (`WeaponDefs.luau`) of `eldoria-weapon-toy-orc-barbed-spear-v2`; the model on the left (`103411409927536`) is superseded |
| `eldoria-weapon-spear-wraith-v1` (`claude/model-spear-68757f`) | U09 | SpearWraith | code mesh `rbxassetid://126305319718890` (`WeaponDefs.luau`) of `eldoria-weapon-toy-wraith-spear-v2`; the model on the left (`131782269465217`) is superseded |
| `eldoria-weapon-dwarf-broadsword-v3` (`feat/weapon-export`) | D01 | SwordDwarfBroad | code mesh `rbxassetid://130047241190209` (`WeaponDefs.luau`) of `eldoria-weapon-toy-dwarf-broadsword-v2`; the model on the left (`73404849386313`) is superseded |
| `eldoria-weapon-dwarf-shortsword-v3` (`feat/weapon-export`) | D02 | SwordDwarfShort | code mesh `rbxassetid://82653095443093` (`WeaponDefs.luau`) of `eldoria-weapon-toy-dwarf-shortsword-v2`; the model on the left (`82570600738878`) is superseded |
| `eldoria-weapon-leaf-blade-sword-v3` (`feat/weapon-export`) | E01 | SwordElfLeafBlade | uploaded: code mesh `rbxassetid://102548132259423` (`WeaponDefs.luau`) |
| `eldoria-weapon-elven-shortsword-v3` (`feat/weapon-export`) | E02 | SwordElfShort | code mesh `rbxassetid://98271213582761` (`WeaponDefs.luau`) of `eldoria-weapon-toy-elf-shortsword-v2`; the model on the left (`108426108888962`) is superseded |
| `eldoria-weapon-arming-sword-v3` (`feat/weapon-export`) | H02 | SwordHumanArming | code mesh `rbxassetid://90265833407184` (`WeaponDefs.luau`) of `eldoria-weapon-toy-human-arming-v2`; the model on the left (`107001409419394`) is superseded |
| `eldoria-weapon-bastard-sword-v3` (`feat/weapon-export`) | H03 | SwordHumanBastard | code mesh `rbxassetid://80167699514992` (`WeaponDefs.luau`) of `eldoria-weapon-toy-human-bastard-v2`; the model on the left (`111340888728017`) is superseded |
| `eldoria-weapon-longsword-v3` (`feat/weapon-export`) | H01 | IronSword | uploaded: code mesh `rbxassetid://140629651417842` (`CodeWeaponMeshes.luau`, no WeaponDefs row) |
| `eldoria-weapon-staff-elder-v1` (`claude/model-staff-ad0a66`) | none in the spec | ElderStaff | not uploaded; shows the StaffElfMoonwood mesh for now, see below |
| `eldoria-weapon-orc-slab-sword-v3` (`feat/weapon-export`) | O01 | SwordOrcSlab (two-handed) | code mesh `rbxassetid://100519249490668` (`WeaponDefs.luau`) of `eldoria-weapon-toy-orc-slab-v2`; the model on the left (`93098504223213`) is superseded |
| `eldoria-weapon-goblin-scrap-sword-v3` (`feat/weapon-export`) | G01 | SwordGoblinScrap | code mesh `rbxassetid://87487633275180` (`WeaponDefs.luau`) of `eldoria-weapon-toy-goblin-scrap-v2`; the model on the left (`73966172129741`) is superseded |
| `eldoria-weapon-goblin-rusty-shortsword-v3` (`feat/weapon-export`) | G02 | SwordGoblinRusty | code mesh `rbxassetid://115373134828941` (`WeaponDefs.luau`) of `eldoria-weapon-toy-goblin-rusty-v2`; the model on the left (`120059692235832`) is superseded |
| `eldoria-weapon-undead-grave-sword-v3` (`feat/weapon-export`) | U01 | SwordUndeadGrave (spec one-and-a-half, one-handed) | code mesh `rbxassetid://93301131512579` (`WeaponDefs.luau`) of `eldoria-weapon-toy-undead-grave-v2`; the model on the left (`128180145116130`) is superseded |
| `eldoria-weapon-orc-war-axe-v3` (`feat/weapon-export`) | O09 | AxeOrcWar (two-handed) | uploaded: code mesh `rbxassetid://121498115759447` (`WeaponDefs.luau`) |
| `eldoria-weapon-dwarf-bearded-axe-v3` (`feat/weapon-export`) | D08 | AxeDwarfBearded (two-handed) | code mesh `rbxassetid://89177451852020` (`WeaponDefs.luau`) of `eldoria-weapon-toy-dwarf-bearded-axe-v2`; the model on the left (`72749763678584`) is superseded |
| no arsenal model | - | OldSword | prototype only |
| no arsenal model | - | WoodenSword | prototype only |
| no arsenal model | - | StoneAxe | prototype only |

ElderStaff has `weaponType = "staff"` (presentation only: generic cast pose, grip and 0.15 s send delay, tuned offline, not Studio-verified; see CASTING-ANIMATION.md). Its `CodeWeaponMeshes.luau` entry borrows the StaffElfMoonwood mesh `rbxassetid://130355314152836` with the same size and grip (not Studio-verified); the prototype parts remain the fallback while the mesh is not loaded. TODO: the elder staff model is not uploaded.

## Coverage and gaps (checked 2026-12-22)

Counts are from the specs on the model branches and `docs/WEAPON-ARSENAL.md` on `feat/weapon-export`; nothing was looked at in Studio, and the model renders were not re-reviewed here.

- Models built locally (spec exists, the longsword and the models of all 52 items are uploaded): 11 swords, 22 daggers, 4 axes, 8 hammers, 8 spears and the elder staff, plus 3 bow/crossbow models on separate branches (bow stays blocked by #12). Of the arsenal list's 100 rows, 48 are built, 3 more exist as library models (H14, E14, B09 bows) and 49 are still to design.
- With a real uploaded mesh id: 53 (the longsword `IronSword` and all 52 `WeaponDefs` items, code mesh). The orc hornbow and the dwarf heavy crossbow are also uploaded, but their model files are not yet in the repository (deferred). The server sets the loaded code-mesh part to white so vertex colours show unchanged; this also affects `IronSword`. The look in Studio is UNVERIFIED.
- Items in the game from `WeaponDefs`: 52. Every built melee model has an item now (the three bow models are separate, see above) (the six formerly missing: O01, G01, G02, U01 swords; O09, D08 axes). O01, O09 and D08 are two-handed per their specs (`hands = 2`) and U01 is one-and-a-half (one-handed here), and they play the two-handed poses (docs/MELEE-ANIMATION.md, Two-handed variants), whose offline clearance check covers these lengths; Studio is UNVERIFIED (O01 4.0 studs, O09 3.9, D08 3.7 as total lengths; per side the numbers to compare are O01 0.80 behind the grip against the sword model's 0.7, and O09 3.5 and D08 3.3 in front against the axe model's 2.4).
- Assignment: every row maps to exactly one spec and one arsenal id (SpearDwarf has none, proposed addition). Name differences: HammerGoblinClubhammer is arsenal G09 "Rock hammer", HammerDwarfGreathammer is D11 "Rune maul", HammerBanditMace is B08 "Cudgel".

### Does the look fit the stats?

Only per class, by design: the stats are class placeholders, not per model.

- Reach, cooldown and the damage index are per class: the 2.8 stud hatchet and the 4.47 stud cleaver share one cooldown, as do the 2.9 stud dwarf short sword and the 4.3 stud bastard sword.
- All 8 spears are 4.8 studs by an override, while the arsenal targets run from 4.0 (goblin) to 6.2 (elf), and all share reach 11. The three two-handed hammers are all 3.3 studs.
- Models intended as Uncommon or Rare (the "Look" column) can still roll Common, because the rarity is rolled per instance.
- Hand-and-a-half swords (Bastard, Leaf blade, Undead grave sword) count as one-handed.
- Cleaver, bastard and leaf-blade body clearance is unverified (see below).

### Designs still missing (arsenal rows with state "new", by people and type)

| People | Swords | Axes | Hammers/clubs | Spears | Bows | Staffs |
| --- | --- | --- | --- | --- | --- | --- |
| Human | H04 rapier | H09 woodsman, H10 battle axe | - | - | - | H15 quarterstaff |
| Elf | E03 moon sabre, E04 ranger's blade | E08, E09, E10 (all three) | E12 briar club | - | - | E15 moonwood staff |
| Dwarf | D03 rune sword, D04 cleft blade | D09 double-bit, D10 great axe | D12 forge hammer | - | D14 heavy crossbow | D15 runic staff |
| Orc | O02, O03, O04 | O10 skull axe | O11 spiked club | - | O14 horn bow | O15 totem staff |
| Goblin | - | G06 hatchet, G07 cleaver | G08 nail club | - | - | - |
| Bandit | B01, B02, B03 (all three) | B06, B07 | - | - | - | - |
| Undead | U02, U03 | U05, U06 | U08 bone club | - | - | U10 lich staff |
| Ogre/troll | T04 | T02 | T01, T03 | T05 | - | - |
| Legendary | L01, L02 | L03 | - | L04 | - | L05 |

Daggers and spears are complete for every people. The biggest holes: no axe built for elves, goblins, bandits or undead (the orc and dwarf axes now have items), no bandit sword, no staff for any people, and nothing for ogres/trolls or the Legendary set.

## Not verified

Everything Studio-side: the balance and feel of reach, cooldown and damage per class, look and grip in hand, welds, swing poses, live drops, spill bags, chests, instance damage in a live fight, shield wear, the broken shield and its display on the equipment panel, the records per grid cell (drop, retake, deposit, death), the `Rarity` attribute, the tooltip bridge, the `WeaponCondition` remote and its display on grid, hotbar, character sheet, loot window and chest panel, mesh loading, body clearance of long daggers and wide spear heads.

**Clearance is UNVERIFIED** also for SwordHumanBastard (0.77 behind the grip) and SwordElfLeafBlade (0.73), while the sword model covers 0.7. **Cleaver clearance is UNVERIFIED**: its mesh (4.471 studs) reaches about 3.71 studs in front of and 0.76 behind the grip point, while the offline axe clearance model covers only 2.4 in front and 0.3 behind. With the unchanged axe poses the mesh may touch the ground or the body; check it in Studio before the upload is used. The hatchet mesh (2.4 in front, 0.4 behind) is 0.1 longer behind the hand than the model; the wider heads are not modelled either.

Note: SwordHumanArming has baseValue 40 (plain Common-look model), the other swords 50: placeholder values.
