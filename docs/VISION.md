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
- Earned gold and bought gold are kept separate; gold never becomes Robux; the owner accepts some pay-to-win through bought gold, priced so that play earns more (ADR 0018 amendment 2026-12-25); use native Roblox monetization and platform policies rather than inventing payment infrastructure.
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
| Reliable PC multiplayer | Eldoria is optimised for PC (owner decision 2026-12-20; mobile is not a target). Test core scenarios with keyboard/mouse (and gamepad where cheap) and multiple clients; set measured performance targets on a PC reference machine. |
| Sustainable delivery and reuse | All adopted runtime dependencies have reviewed decisions and pinned versions; mandatory checks pass; track verified coverage and reduce duplicated implementations without weakening gameplay quality. |

See [PRD](PRD.md) for functional requirements and linked delivery issues.


Meaningful preparation is a product principle: players choose visibly equipped gear, spells and supplies, and balance finite spatial carrying capacity against the value of discoveries. Gear choices and intuitive inventory interactions must support all playable races and supported input devices. See [inventory design](INVENTORY-DESIGN.md).


Prefer native Roblox capabilities and proven reusable gameplay components so development effort is spent on the distinctive world and player experience. See [reuse strategy](REUSE-STRATEGY.md).


## Refined objectives and proposed success criteria

Each objective has a single indicator, target and release horizon; baselines remain unmeasured unless explicitly evidenced. Formative samples are acceptance checks, not population estimates.

| Goal | Indicator | Proposed target | Horizon |
| --- | --- | --- | --- |
| GOAL-008 Understand the first adventure | Share of first-time playtesters completing a guided prepare–explore–extract–upgrade loop unaided | At least 8 of 10 first-time participants in a formative test | Greenvale vertical-slice acceptance |
| GOAL-009 Enjoy responsive skill-based combat | Share of playtesters rating combat controls and feedback at least 4 out of 5 | At least 8 of 10 participants in a formative test | Combat vertical-slice acceptance |
| GOAL-010 Reward curiosity and exploration | Share of playtesters independently discovering an optional landmark and its reward | At least 7 of 10 participants on the initial Greenvale route | Greenvale content acceptance |
| GOAL-011 Make carrying choices meaningful | Share of playtesters correctly choosing and packing a loadout for a stated expedition | At least 8 of 10 participants without moderator help | Inventory vertical-slice acceptance |
| GOAL-012 Enable distinct viable equipment builds | Number of distinct starter combat styles completing the same representative PvE encounter without paid items | At least 3: melee with shield, ranged and magic | Combat and magic feature acceptance |
| GOAL-013 Reward crafting and settlement progression | Share of playtesters completing their first useful crafted item and settlement upgrade from earned materials | At least 8 of 10 participants in a formative test | First settlement upgrade acceptance |
| GOAL-014 Let players resume with confidence | Share of defined normal-disconnect and recoverable-failure cases restoring the expected authoritative state | 100% of the approved recovery matrix | Before enabling persistent progression |
| GOAL-015 Make essential gameplay accessible across inputs | Share of essential inventory and expedition tasks completable on each supported input type without drag-only or hover-only interaction | 100% of the agreed task matrix on keyboard/mouse, touch and gamepad | Before vertical-slice release |
| GOAL-016 Keep item trading trustworthy | Number of unexplained item or gold conservation failures in the approved trade fault matrix | 0 | Before enabling direct or cross-server trade |
| GOAL-017 Make product decisions discoverable | Share of representative documentation queries returning the intended page or a relevant result in the first five results | At least 9 of 10 curated queries | Before publishing the refined specification |
| GOAL-018 Keep essential progression free | Number of essential core-loop or competitive capabilities requiring a Robux purchase | 0 | Before enabling monetization |
