# Weapon items (hammer, spear, dagger, sword, axe): data, drops, visuals

Status: implemented as code and Lune tests; **nothing verified in Studio**. All stats are placeholders (`statsStatus = "placeholder-playtest-pending"`). Design: docs/WEAPON-ITEM-DESIGN.md.

## What exists

- `src/shared/Eldoria/WeaponDefs.luau`: 46 rows (8 hammers, 8 spears, 22 daggers, 6 swords, 2 axes), validated through `DefinitionRegistry` (`REGISTRY_SPEC`) in the Lune tests; the server runs `WeaponLoot.validate` for enemy drops at start (chests have no such gate). `ItemData` merges them as Tool items (ids like `HammerOrcMaul`, `SpearHuman`, `DaggerBanditBoot`, `SwordHumanArming`, `AxeOrcCleaver`). The older hand-made IronSword, OldSword, WoodenSword and StoneAxe are not in this table.
- All swords and axes are one-handed (`hands = 1`). SwordHumanBastard and SwordElfLeafBlade are hand-and-a-half models (the leaf-blade spec says `oneAndHalf`; the bastard spec has no `hands` field, the arsenal describes a long grip); there is no such class and no two-handed sword pose. Footprints are the owner numbers whatever the length: sword 2x4, axe 2x3, dagger 1x2. The axes have no `HarvestBonus`.
- Definition damage is `ItemData.Damage` (= `row.damage`: base 16 times a people factor, integer). With the instance layer (section Instances) the melee swing uses the best owned record's resolved damage and falls back to this value; the race `DamageMult` still applies afterwards, to mobs only, so tooltip `damage` excludes it. Every class has the same ratio for now because reach 9 and cooldown 0.6 s are still the same for every tool.
- Stored as data only, NOT applied: `damageMin/Max` (per-hit design range), `cooldown`, `reach`, `minRange`, `guard`, `bonusArmor` (design 7.3). Applying them needs slice 1b (last-swing rule, client send gate, minRange) and 1c (guard).
- Drops (server only, `src/server/WeaponLoot.luau`): Goblin and Kobold drop goblin weapons, Bandit drops bandit weapons, Skeleton drops undead weapons, 6 % per kill; chests carry one weapon group (weight 4 of 134, about 3 %). Human, elf, dwarf and orc weapons, so all swords and axes, come **from chests only**: no enemy maps to those peoples. Inside the group the class weights are sword 6, dagger 5, spear 3, hammer 2, axe 1 (sum 17), each split evenly over the rows of the class: about 5.9 % per sword, 2.9 % per axe, 2.2 % per spear, 1.5 % per hammer, 1.3 % per dagger. The axe weight is low because only two axes share it. Weapons are plain definitions in inventory, loot and bags; rarity, damage roll and condition exist only as derived session instances (next section).
- Hotbar: 6 slots, 3 taken by starter tools; new weapons auto-pin into free slots. Owned tools without a slot are materialised into the Backpack by `EldoriaHotbar.server` (`materialiseOverflow`) so the default Backpack UI, which the client enables on overflow, can equip them; a proper assign UI is issue #93 (UI team). Such spare tools are silent and do not count as equipped for the death rules until used once, so a never-equipped spare drops on death like other unequipped items (a two-handed spare refused by the shield guard may still count as equipped). This overflow path is NOT verified in Studio.
- Bows and crossbows never drop (`WeaponLoot.validate` rejects both); only the Studio-only test kit grants them (docs/RANGED-ANIMATION.md section 9).

## Instances (session only)

`src/server/WeaponInstances.luau` (pure, `ItemRules` and the rows injected) gives every owned unit of the 46 `WeaponDefs` items a server-side record `{ uid, itemId, rarity, damageRoll, condition, rev, schemaVersion }`. Legacy tools (IronSword, OldSword, WoodenSword, StoneAxe, pickaxe, staff) and the bow have none. Saves are off: records are lost when the server ends.

- **Rarity:** ordinary weights Common 60, Uncommon 25, Rare 11, Epic 3.5, Legendary 0. The table is checked at start; a bad one disables the whole layer (warning, definition damage) and never reaches `ItemRules.rollRarity`. If the roller still returned Legendary: one reroll, then Epic.
- **Damage:** `damageRoll` is an integer in [round(0.85 D), round(1.15 D)], D = `ItemData.Damage`. This is an interim range for the fixed 0.6 s cooldown; the row fields `damageMin/Max` are still not used. Effective damage = `max(1, round(scaledStat(damageRoll, rarity) * effectiveStatMult(condition)))`.
- **Determinism rule:** a record depends only on (server salt, UserId, itemId, k), and the pool of an item is exactly k = 1..owned count. When the count drops the highest k goes first; when it rises again the same record returns. Drop and retake, death, respawn and rejoining the same server therefore cannot reroll. The salt is drawn once per server and is not in the uid (`wi-<UserId>-<itemId>-<k>`), a log or an attribute.
- **Best record:** the held weapon uses the best owned record of its itemId (rarity, then `damageRoll`, then lower k), because only one Tool per itemId is materialised.
- **Cap:** 64 records per player, ranked by itemId and k, independent of the pickup order. Units beyond it have no record and use the definition damage.
- **Combat:** the server installs the resolver through `SurvivorCorePort.setWeaponResolver` into `Combat.setWeaponResolver`. Only melee damage changes; range and cooldown do not. A missing, throwing or out-of-range result (outside 1..10000) keeps the definition damage.
- **Tool attribute `Rarity`:** display only, set when the Tool is made; it is not refreshed if a better unit is picked up while the Tool exists. The resolver never reads it.

Limits: which physical unit leaves is not tracked, so dropping "the bad one" always drops the highest k. Two pickups at the same k share one roll in a session, and another player who picks up a dropped weapon gets a roll of their own. No persistence, wear events, repair, affixes, Rare+ names or visual states. The broken multiplier (x0.5) exists but nothing wears weapons yet; the determinism rule recreates records fresh, so wear needs the instance carrier (slice 2a) first. The generator is a game roll, not cryptography.

### Tooltip payload (contract for issue #93)

The server BindableFunction `EldoriaGetWeaponTooltip` in ServerStorage, invoked with `(player, itemId)`, returns the best record as a plain table, or nil (not owned, not a `WeaponDefs` item, beyond the cap). There is no remote; issue #93 decides the transport.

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

## Visuals and precedence

Approved Studio template > code mesh (`CodeWeaponMeshes` + `WeaponDefs.codeMeshEntry`) > prototype. Until a `meshId` exists the prototype builds are used (spear, hammer, dagger have simple parts, all grips come from `WeaponGrips`). Swords and axes use the fixed inline prototypes of `makeToolInstance`: every sword is the same 5.1-stud build and every axe the same 2.7-stud build, so the prototype length does **not** match the models (e.g. arming sword 3.7, dwarf short sword 2.9, cleaver 4.471).

Per-item grip roll: `WeaponGrips.byItem` has one entry, `AxeOrcCleaver = { gripRollDeg = 180 }`, because the cleaver model has its edge on +Y while the hatchet edge is on -Y (the forward edge) and needs none. Animation aliases: `MeleeAnimations.itemAnimationType` (empty). Two models have a grip off the mesh centre line: `gripPosY` (hatchet +0.174, cleaver -0.173 studs) goes through `codeMeshEntry` into `Tool.Grip`; it does not affect prototypes. All grip offsets and the edge direction are predictions from the model specs.

## How to add the asset id after the upload

1. Upload the **vertex-colour FBX** (`<id>.fbx`), not the `-textured.fbx`: the code-mesh path sets no `SurfaceAppearance`, so a textured-only mesh would look uncoloured. For the textured FBX use an Approved Studio template instead. Uploads are permanent and need the owner's own import.
2. Import scale: 1/28 at import or raw 28x; both sizes are accepted (`expectedMeshSizeAlt`); a mixed size is rejected and the weapon stays on the prototype.
3. In `WeaponDefs.luau` set `meshId = "rbxassetid://<digits>"` on that row. `codeMeshEntry` then provides size, expected mesh size, `gripOffsetStuds` and `gripPosY`; the server merges it at start. Run `lune run tests/run.luau`.
4. Check in a disposable Studio place: scale, grip, edge direction, collision. Record the asset id with provenance in the asset catalog.

## SYNC: models, arsenal ids and items

"Model / spec" is the file `assets/specs/<id>.json` on the named branch (none of these branches is merged). Arsenal ids are those of `docs/WEAPON-ARSENAL.md` on `feat/weapon-export`. Update the status here when a `meshId` is entered.

| Model / spec (branch) | Arsenal id | Item id | Status |
| --- | --- | --- | --- |
| `eldoria-weapon-hatchet-v3` (`feat/weapon-export`) | H08 | AxeHumanHatchet | not uploaded |
| `eldoria-weapon-cleaver-v3` (`feat/weapon-export`) | O08 (id not in the spec) | AxeOrcCleaver | not uploaded |
| `eldoria-weapon-dagger-bandit-v1` (`claude/model-dagger-8f252a`) | B11 | DaggerBandit | not uploaded |
| `eldoria-weapon-dagger-bandit-boot-v1` (`claude/model-dagger-8f252a`) | B05 | DaggerBanditBoot | not uploaded |
| `eldoria-weapon-dagger-bandit-short-v1` (`claude/model-dagger-8f252a`) | B12 | DaggerBanditShort | not uploaded |
| `eldoria-weapon-dagger-bandit-stiletto-v1` (`claude/model-dagger-8f252a`) | B04 | DaggerBanditStiletto | not uploaded |
| `eldoria-weapon-dagger-dwarf-v1` (`claude/model-dagger-8f252a`) | D05 | DaggerDwarf | not uploaded |
| `eldoria-weapon-dagger-dwarf-chisel-v1` (`claude/model-dagger-8f252a`) | D07 | DaggerDwarfChisel | not uploaded |
| `eldoria-weapon-dagger-dwarf-mining-v1` (`claude/model-dagger-8f252a`) | D06 | DaggerDwarfMining | not uploaded |
| `eldoria-weapon-dagger-elf-v1` (`claude/model-dagger-8f252a`) | E05 | DaggerElf | not uploaded |
| `eldoria-weapon-dagger-elf-stiletto-v1` (`claude/model-dagger-8f252a`) | E07 | DaggerElfStiletto | not uploaded |
| `eldoria-weapon-dagger-elf-thorn-v1` (`claude/model-dagger-8f252a`) | E06 | DaggerElfThorn | not uploaded |
| `eldoria-weapon-dagger-goblin-v1` (`claude/model-dagger-8f252a`) | G05 | DaggerGoblin | not uploaded |
| `eldoria-weapon-dagger-goblin-hook-v1` (`claude/model-dagger-8f252a`) | G04 | DaggerGoblinHook | not uploaded |
| `eldoria-weapon-dagger-goblin-shiv-v1` (`claude/model-dagger-8f252a`) | G03 | DaggerGoblinShiv | not uploaded |
| `eldoria-weapon-dagger-human-v1` (`claude/model-dagger-8f252a`) | H16 | DaggerHuman | not uploaded |
| `eldoria-weapon-hunting-dagger-v3` (`feat/weapon-export`) | H05 | DaggerHumanHunting | not uploaded |
| `eldoria-weapon-rondel-dagger-v3` (`feat/weapon-export`) | H06 | DaggerHumanRondel | not uploaded |
| `eldoria-weapon-dagger-human-short-v1` (`claude/model-dagger-8f252a`) | H17 | DaggerHumanShort | not uploaded |
| `eldoria-weapon-dagger-human-throwing-v1` (`claude/model-dagger-8f252a`) | H07 | DaggerHumanThrowing | not uploaded |
| `eldoria-weapon-dagger-orc-v1` (`claude/model-dagger-8f252a`) | O06 | DaggerOrc | not uploaded |
| `eldoria-weapon-dagger-orc-bone-v1` (`claude/model-dagger-8f252a`) | O05 | DaggerOrcBone | not uploaded |
| `eldoria-weapon-dagger-tusk-v1` (`claude/model-dagger-8f252a`) | O07 | DaggerTusk | not uploaded |
| `eldoria-weapon-dagger-undead-v1` (`claude/model-dagger-8f252a`) | U04 | DaggerUndead | not uploaded |
| `eldoria-weapon-hammer-bandit-mace-v1` (`claude/model-hammer-a63811`) | B08 | HammerBanditMace | not uploaded |
| `eldoria-weapon-hammer-dwarf-greathammer-v1` (`claude/model-hammer-a63811`) | D11 | HammerDwarfGreathammer | not uploaded |
| `eldoria-weapon-hammer-elf-oakmace-v1` (`claude/model-hammer-a63811`) | E11 | HammerElfOakmace | not uploaded |
| `eldoria-weapon-hammer-goblin-clubhammer-v1` (`claude/model-hammer-a63811`) | G09 | HammerGoblinClubhammer | not uploaded |
| `eldoria-weapon-hammer-human-flangedmace-v1` (`claude/model-hammer-a63811`) | H11 | HammerHumanFlangedmace | not uploaded |
| `eldoria-weapon-hammer-human-warhammer-v1` (`claude/model-hammer-a63811`) | H12 | HammerHumanWarhammer | not uploaded |
| `eldoria-weapon-hammer-orc-maul-v1` (`claude/model-hammer-a63811`) | O12 | HammerOrcMaul | not uploaded |
| `eldoria-weapon-hammer-undead-gravemaul-v1` (`claude/model-hammer-a63811`) | U07 | HammerUndeadGravemaul | not uploaded |
| `eldoria-weapon-spear-bandit-v1` (`claude/model-spear-68757f`) | B10 | SpearBandit | not uploaded |
| `eldoria-weapon-spear-dwarf-v1` (`claude/model-spear-68757f`) | none (proposed addition) | SpearDwarf | not uploaded |
| `eldoria-weapon-spear-elf-v1` (`claude/model-spear-68757f`) | E13 | SpearElf | not uploaded |
| `eldoria-weapon-spear-goblin-v1` (`claude/model-spear-68757f`) | G10 | SpearGoblin | not uploaded |
| `eldoria-weapon-spear-halberd-v1` (`claude/model-spear-68757f`) | D13 | SpearHalberd | not uploaded |
| `eldoria-weapon-spear-human-v1` (`claude/model-spear-68757f`) | H13 | SpearHuman | not uploaded |
| `eldoria-weapon-spear-orc-v1` (`claude/model-spear-68757f`) | O13 | SpearOrc | not uploaded |
| `eldoria-weapon-spear-wraith-v1` (`claude/model-spear-68757f`) | U09 | SpearWraith | not uploaded |
| `eldoria-weapon-dwarf-broadsword-v3` (`feat/weapon-export`) | D01 | SwordDwarfBroad | not uploaded |
| `eldoria-weapon-dwarf-shortsword-v3` (`feat/weapon-export`) | D02 | SwordDwarfShort | not uploaded |
| `eldoria-weapon-leaf-blade-sword-v3` (`feat/weapon-export`) | E01 | SwordElfLeafBlade | not uploaded |
| `eldoria-weapon-elven-shortsword-v3` (`feat/weapon-export`) | E02 | SwordElfShort | not uploaded |
| `eldoria-weapon-arming-sword-v3` (`feat/weapon-export`) | H02 | SwordHumanArming | not uploaded |
| `eldoria-weapon-bastard-sword-v3` (`feat/weapon-export`) | H03 | SwordHumanBastard | not uploaded |
| `eldoria-weapon-longsword-v3` (`feat/weapon-export`) | H01 | IronSword | uploaded: code mesh `rbxassetid://140629651417842` (`CodeWeaponMeshes.luau`, no WeaponDefs row) |
| `eldoria-weapon-staff-elder-v1` (`claude/model-staff-ad0a66`) | none in the spec | ElderStaff | not uploaded; TODO, see below |
| no arsenal model | - | OldSword | prototype only |
| no arsenal model | - | WoodenSword | prototype only |
| no arsenal model | - | StoneAxe | prototype only |

TODO ElderStaff: the item deliberately has no `weaponType`. There is no staff pose, grip or melee animation data, so `weaponType = "staff"` must not be set before that data exists. Until then the model has no code-mesh path (an entry needs a `weaponType`).

## Not verified

Everything Studio-side: look and grip in hand, welds, swing poses, live drops, spill bags, chests, instance damage in a live fight, the `Rarity` attribute, the tooltip bridge, mesh loading, body clearance of long daggers and wide spear heads.

**Clearance is UNVERIFIED** also for SwordHumanBastard (0.77 behind the grip) and SwordElfLeafBlade (0.73), while the sword model covers 0.7. **Cleaver clearance is UNVERIFIED**: its mesh (4.471 studs) reaches about 3.71 studs in front of and 0.76 behind the grip point, while the offline axe clearance model covers only 2.4 in front and 0.3 behind. With the unchanged axe poses the mesh may touch the ground or the body; check it in Studio before the upload is used. The hatchet mesh (2.4 in front, 0.4 behind) is 0.1 longer behind the hand than the model; the wider heads are not modelled either.

Note: SwordHumanArming has baseValue 40 (plain Common-look model), the other swords 50: placeholder values.
