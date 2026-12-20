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

## Design work still needed

Define the loss/recovery rules for death, resource respawn economy, race balance, crafting progression, enemy encounter pacing, tutorial/onboarding, multiplayer cooperation, and endgame goals. Add measurable acceptance criteria before implementation.

## Target economy and replayability (planned)

The intended loop is prepare → explore → fight/discover/gather → extract → secure loot → craft, trade, repair and improve the settlement → prepare again. Players can stop at any time under the documented recovery rules. The world and enjoyable combat are the primary reasons to return.

- Distinguish item definitions, unique instances, stackable consumables, secured loot and trade eligibility.
- Durable equipment, explicitly limited-use equipment, rechargeable magical abilities, arrows, scrolls and potions coexist. Show remaining uses and repair/recharge costs; reserve ordinary starter equipment for reliable earnable access.
- Gold is earned in play. Crafting, repairs and material consumption are sinks; trades transfer value and only disclosed fees remove gold.
- Initial professions: smithing, woodworking, alchemy and enchanting. Direct trade precedes cross-server marketplace.
- Optional Robux purchases use native platform flows; favor cosmetic benefits and avoid pay-to-win, paid random rewards or artificial pressure. Gold and Robux remain separate.
- Validate balance with deterministic simulations and playtests; usage counts, drop rates and costs are hypotheses, not established balancing values.

See [PRD](PRD.md) and GitHub epics [#4](https://github.com/RobWin/eldoria/issues/4)–[#7](https://github.com/RobWin/eldoria/issues/7).


## Planned inventory and equipment

The inventory combines Diablo II-style spatial packing, DayZ-inspired equipment-dependent capacity, Minecraft-style quick access and fantasy extraction preparation. See [Inventory and equipment design](INVENTORY-DESIGN.md) and epics [#24](https://github.com/RobWin/eldoria/issues/24), [#25](https://github.com/RobWin/eldoria/issues/25), [#26](https://github.com/RobWin/eldoria/issues/26).
