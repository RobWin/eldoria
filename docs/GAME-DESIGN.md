# Game design

## Core loop

Choose a race and prepare with available supplies. Explore Greenvale, harvest resource nodes, collect pickups, and encounter creatures. Use loot to craft and equip improved tools, then venture farther and return with resources that support future progression.

## Systems present in the current snapshot

- Four race choices with differing visual/stat profiles.
- Wood, stone, herbs, crafted equipment, consumables, and creature loot.
- Resource nodes with depletion and respawn behavior.
- Melee encounters and enemy drops.
- Inventory/crafting panels and a starter supply chest.
- Day/night and client-side rain/storm effects.

## Combat: dodge and shield block

Grounded sword combat: no jumps, no acrobatics, no parry. The server decides everything; the numbers are the tunable `DEFAULTS` of `DodgeRules` and `BlockRules`. Tested in Lune only, not verified in Studio.

| Rule | Dodge roll (V / ButtonB) | Shield block (hold right mouse / ButtonL2) |
| --- | --- | --- |
| Needs | 25 Energy, 1.6 s since the last roll | a shield in the offhand (WoodenShield: 6 Wood) and 20 Energy to raise it |
| Protection | first 0.35 s of the 0.45 s roll | from 0.15 s after raising, attacks from the front 120 degrees |
| Price | 25 Energy | the raw damage of each blocked hit as Energy |
| Vulnerable | rest of the roll and 0.4 s getting up: no attack, no block, half speed | sides and back; at 0 Energy the guard breaks: 1 s without block and attack |
| Energy regeneration | pauses until 1 s after the roll | none while blocking |
| Movement | recovery at half speed, no sprint | half speed, no sprint, no attack; a roll ends the block |

- The hit that breaks the guard is still blocked. A block button held through a roll or a guard break raises the shield again afterwards, as soon as there are 20 Energy; after focus loss, an opened panel, death, respawn or taking the shield off it has to be pressed again.
- The 20 Energy (`minRaiseEnergy`) gate only the raise; a shield that is already up stays up below that. While walking with the block button held, Energy does not regenerate; standing still it does, so after a guard break a held shield rises again once there are 20 Energy, but not while the player keeps walking (UNVERIFIED in Studio).
- Studio-only prototype `EldoriaDirectionalMelee`: fighting costs no Energy. Blocking, rolling and the sword combo are free, a guard never breaks, and Energy keeps coming back meanwhile; blocking is one button without a direction. Sprint, jump and swimming cost Energy as always. See [DIRECTIONAL-MELEE.md](DIRECTIONAL-MELEE.md).
- Known limits: a blocked hit has no own feedback yet (hit feedback observes health drops); the client learns about the lock one network trip late, so a swing in that window can animate and be refused; the facing of the victim is client-owned.

## Fall damage

A fall costs a part of MaxHealth. Its height is the last ground the character stood on minus the ground it lands on, so a jump adds nothing. The numbers are `SAFE_HEIGHT` and `DEATH_HEIGHT` in `FallDamageRules`. Tested in Lune only, not verified in Studio.

| Height (studs) | Cost |
| --- | --- |
| up to 10 | nothing |
| between | (height - 10) / 38 of MaxHealth: 16 costs 16 %, 24 costs 37 %, 35 costs 66 % |
| 48 and more | death |

- Reasoning: rough figures for falls of real people, scaled by body height to the size of a character. The lower limit stays above the highest jump (elf, measured 9.59 studs).
- Each race has a factor on the height before this rule (`FallMult` in `RaceData`; no race counts as 1). This is a game decision, not a measurement:

| Race | Factor | Safe up to (studs) | Death from (studs) |
| --- | --- | --- | --- |
| Elf | 0.75 | 13 | 64 |
| Dwarf | 0.9 | 11 | 53 |
| Human | 1.0 | 10 | 48 |
| Orc | 1.1 | 9 | 44 |

- Dodge, shield and armour do not help. A deadly fall is a normal death with the normal loss of the run.
- Water, swimming and holding on to a truss end a fall without damage. Any other sudden stop is a landing, also a catch on a ladder that is no `TrussPart`.
- On in the realms and the sandbox, off in the hub (`PlaceConfig` `fallDamage`). Only players take it.
- Server code that moves a player character must call `FallDamage.moved(character)` right before; it then has 1 s of grace, as after a spawn.
- Lag: after a server hitch or frozen client positions a way down of 36 studs per second of the gap plus 2, at most 45.2, counts as walked, so running down stairs costs nothing. The positions may catch up over 0.5 s.
- Standing still counts as such a gap as well: for 0.5 s after it, ground seen right below the feet lowers the start of the fall. A drop onto ground more than 10 studs below is not affected.
- Known limits:
  - The client owns the physics of its character, so a cheating client can avoid the damage.
  - A drop of up to about 45 studs that hides completely inside one such gap can be forgiven. For an orc, who dies from 44, that includes a deadly one.
  - Walking down more than 45 studs inside one gap is still billed as a fall.
  - A face steeper than 60 degrees counts as ground below 60 studs per second, so a slide of any length at that speed costs nothing.

## Steep ground and falling water

Mountains, cliffs and walls steer the route, so nobody walks, hops or swims up them ([#589](https://github.com/RobWin/eldoria/issues/589)). The numbers are in `ClimbRules`; `EldoriaClimbGuard.client` applies them to the player's own character. A Studio test on 2026-12-30 (copy of the elf glade look-dev place) confirmed the 50 degree limit on smooth ramps and the pull of falling terrain water, but a character still hopped 16 to 38 studs up all 18 steep rock and terrain faces. With the rules below the fourth test still got above 20 studs on 5 of 18 faces, all over ledges on which a character can stand; faces without such a ledge ended at 7 to 14 studs. One jump along a wall gives at most 9.5 studs instead of 28 (sixth test); a jump in the open is unchanged.

- Ground steeper than 50 degrees (`MAX_SLOPE`) does not carry a character: it slides down. Intended ways reach at most 44.3 degrees; new stairs, ramps and paths must stay below 50.
- With only such ground under the feet there is no jump. Broad ground (at least about 1.4 studs of ledge, at most 45 degrees) is a new start for jumps once the character has stood there for 0.1 seconds. Without a new start a jump works only up to 3 studs (`MAX_GAIN`) above the last one from a narrow flat spot, and up to 1 stud (`WALL_GAIN`) from a contact beside the body, so nobody hops from ledge to ledge up a wall. Jumping out of the water, off a ladder and out of a seat always works.
- A jump along a wall is cut to about the height of one in the open (7.3 studs): the guard ends the push of the engine after 0.05 seconds (`TAKEOFF_SECONDS`). A few studs more remain possible.
- On ground between 45 and 50 degrees a character walks, but higher than 3 studs above the last start it cannot jump.
- Climbing works only at a `TrussPart`. Stacks of thin parts that look like a ladder to the engine cannot be climbed; a new ladder needs a `TrussPart`.
- Terrain water that drops by 4 studs or more to a neighbouring terrain cell, or by 8 studs into open air, is falling water. It carries a swimmer down with 14 studs per second (`CARRY_SPEED`). Lakes, calm rivers and the pool below a fall are not affected.
- Known limits:
  - The client owns the physics of its character, so a cheating client can switch this off.
  - Ledges wide enough to stand on still allow a jump each.
  - From the top of a fence or post higher than 3 studs nobody jumps further up.
  - A raised pool with a rim of parts 8 studs or more above the ground around it counts as falling water at its edge.

## Air and swimming

Nobody stays in the water forever ([#590](https://github.com/RobWin/eldoria/issues/590), owner decision 2026-12-29). The numbers are start values in `BreathRules`, not tuned in play. Air, damage, refill and Energy cost were measured in Studio on 2026-12-30 and match; a tired swimmer, also with the sprint key held, got out of the moon pool of the elf glade with full health in 8 of 8 tries.

- Air empties in 15 seconds while the head is under water and refills in 4 seconds above it. The air bar shows only while the air is not full.
- Without air a character loses 10 % of MaxHealth every second. Armour does not help. Drowning is a normal death with the normal loss of the run.
- Swimming without ground under the feet costs 2 Energy per second, so a rested character swims about 50 seconds. Energy does not come back meanwhile. Sprinting in water costs extra as on land.
- Who sank cannot sprint in the water until 40 Energy are back (`RESTED`), also with the key held.
- Without Energy a swimmer sinks with 4 studs per second and loses air, until 15 Energy are back or the character is out of the water. Near the bed (feet up to 3 studs above it, 5 while it sinks) it pays nothing and gets Energy back, so it can swim up again or walk ashore; its air keeps running out while the head is under water.
- Standing in shallow water costs nothing. A new character starts with full air.
- On in the realms and the sandbox, off in the hub (`PlaceConfig` `drowning`), like fall damage.
- Known limits: only terrain water counts. A cheating client can refuse to sink, but the server still takes its air.

## Design work still needed

Define the loss/recovery rules for death, resource respawn economy, race balance, crafting progression, enemy encounter pacing, tutorial/onboarding, multiplayer cooperation, and endgame goals. Add measurable acceptance criteria before implementation.

## Target economy and replayability (planned)

The intended loop is prepare → explore → fight/discover/gather → extract → secure loot → craft, trade, repair and improve the settlement → prepare again. Players can stop at any time under the documented recovery rules. A run that only gathers resources (hunting, wood, stone, herbs, gems) is a full extraction; no artifact, relic or kill is required, and the loss rules stay unchanged (owner, 2026-12-25). The world and enjoyable combat are the primary reasons to return.

- Distinguish item definitions, unique instances, stackable consumables, secured loot and trade eligibility.
- Durable equipment, explicitly limited-use equipment, rechargeable magical abilities, arrows, scrolls and potions coexist. Show remaining uses and repair/recharge costs; reserve ordinary starter equipment for reliable earnable access.
- Gold is earned in play. Crafting, repairs and material consumption are sinks; trades transfer value and only disclosed fees remove gold.
- Initial professions: smithing, woodworking, alchemy and enchanting. Direct trade precedes cross-server marketplace.
- Optional Robux purchases use native platform flows; favor cosmetic benefits and avoid pay-to-win beyond the bought gold stated below, paid random rewards or artificial pressure. Earned gold and bought gold are tracked as separate balances; Robux to gold is one-way and never converted back, bought gold may be used in player trade and the marketplace and may buy combat gear (owner-accepted pay-to-win, priced high so that a few hours of play earn more than buying it), but never random items or Robux-priced listings, and everything stays earnable (ADR 0018, amendment 2026-12-25).
- Validate balance with deterministic simulations and playtests; usage counts, drop rates and costs are hypotheses, not established balancing values.

See [PRD](PRD.md) and GitHub epics [#4](https://github.com/RobWin/eldoria/issues/4)–[#7](https://github.com/RobWin/eldoria/issues/7).


## Planned inventory and equipment

The inventory combines Diablo II-style spatial packing, DayZ-inspired equipment-dependent capacity, Minecraft-style quick access and fantasy extraction preparation. See [Inventory and equipment design](INVENTORY-DESIGN.md) and epics [#24](https://github.com/RobWin/eldoria/issues/24), [#25](https://github.com/RobWin/eldoria/issues/25), [#26](https://github.com/RobWin/eldoria/issues/26).
