# Eldoria vision

Eldoria is a cooperative open-world fantasy survival and extraction RPG for Roblox. Players create a human, elf, dwarf or orc adventurer, explore a changing realm of forests, mountains, rivers, ruins and castles, fight creatures, discover rare artifacts, and build a lasting home.

Every expedition offers a meaningful choice: prepare a loadout, explore, take risks, collect useful loot, return to safety, and turn discoveries into new capabilities. Players can enjoy a short adventure or a longer journey, leave at any time, and resume under clear and fair recovery rules.

The world supports multiple ways to thrive: explorers, warriors, crafters, builders and merchants. A player-driven economy connects gathering, crafting, equipment maintenance, consumables, professions and trade. Valuable items have different lifecycles: some remain meaningful permanent possessions, some wear down, and powerful limited-use items or magical charges create interesting tactical choices and renewable demand.

Eldoria earns sustainable Roblox revenue by delivering an experience players voluntarily return to and by offering transparent optional purchases. Essential progression and competitive opportunities remain accessible without Robux. Revenue must not depend on frustrating depletion, paid randomness, artificial scarcity or pressure to purchase.

## Product principles

- The world and enjoyable moment-to-moment gameplay come first; reward curiosity, skill, creativity and cooperation.
- Character identity comes from race, appearance, equipment and player choices, with no mandatory race/class lock-in.
- Risk applies to clearly identified unsecured expedition loot, not arbitrary loss of permanent progression or normal disconnections.
- Personal settlements are protected, persistent and useful.
- Equipment variety and meaningful item sources and sinks support a fair, sustainable economy.
- Earned gold and Robux are separate; use native Roblox monetization and platform policies rather than inventing payment infrastructure.
- Preserve progress across sessions; support desktop, touch and gamepad controls.
- The server owns gameplay outcomes, transactions and persistent progression.
- Prefer a small polished playable loop over many shallow systems, and native Roblox capabilities over unnecessary custom infrastructure.
- Art assets must be coherent, performant, licensed and maintainable.

## Proposed success objectives

These are design objectives; quantitative targets require a baseline and playtest evidence rather than invented forecasts.

| Objective | Evidence / measure |
| --- | --- |
| Enjoyable first adventure | Players can complete a prepare/explore/return/upgrade loop; observe completion, abandonment and satisfaction. |
| Meaningful long-term progression | Returning players pursue diverse goals, equipment builds, professions and settlement improvements. |
| Sustainable economy | Measure item creation/consumption, currency sources/sinks, price trends and availability of starter gear. |
| Trust and fairness | Track recovery failures, duplicate grants, trade disputes and free vs paid gameplay opportunities. |
| Sustainable revenue | Measure voluntary purchase conversion, revenue and purchase-related complaints alongside gameplay satisfaction and retention. |
| Reliable mobile multiplayer | Test core scenarios on supported input types and multiple clients; set measured performance targets. |
| Sustainable delivery and reuse | All adopted runtime dependencies have reviewed decisions and pinned versions; mandatory checks pass; track verified coverage and reduce duplicated implementations without weakening gameplay quality. |

See [PRD](PRD.md) for functional requirements and linked delivery issues.


Meaningful preparation is a product principle: players choose visibly equipped gear, spells and supplies, and balance finite spatial carrying capacity against the value of discoveries. Gear choices and intuitive inventory interactions must support all playable races and supported input devices. See [inventory design](INVENTORY-DESIGN.md).


Prefer native Roblox capabilities and proven reusable gameplay components so development effort is spent on the distinctive world and player experience. See [reuse strategy](REUSE-STRATEGY.md).
