# Product requirements

## Product scope and stakeholders

Eldoria is a multiplayer fantasy survival and extraction RPG for Roblox. See [Vision](VISION.md). Primary stakeholders are solo/cooperative players, explorers and combat-focused players, crafters/traders/builders, and game developers/operators. The first release is a polished Greenvale vertical slice; additional biomes, guilds, dragons, large sieges and advanced endgame features follow only after the core loop is enjoyable and reliable.

## Current implementation baseline

The Studio snapshot contains race selection (Elf, Human, Dwarf, Orc), inventory, gathering, crafting, consumable use, weapon equip, melee combat, enemy and resource-node behavior, loot chests, pickups, day/night, weather, persistence logic, a modular creature/asset factory and Greenvale world folders/terrain. These observations are not proof that each flow works; tests and playtest coverage remain incomplete. Preserve the existing place and source while improving incrementally.

## Functional requirements

Stable requirement IDs below are provisional until a Systems42 migration decision is accepted. GitHub issues track delivery; the PRD defines product scope.

| ID | Requirement | Priority | Delivery |
| --- | --- | --- | --- |
| FR-001 | Select and customize a fantasy race; equip visually distinct gear and develop flexible professions or combat specializations. | Must | Existing capability; coverage gaps to be tracked |
| FR-002 | Explore connected regions with meaningful landmarks, quests, resource gathering, enemies, dungeons and rare artifacts. | Must | [#1](https://github.com/RobWin/eldoria/issues/1) |
| FR-003 | Prepare, deploy, collect unsecured loot and extract it to secured storage; clearly communicate loss and recovery rules before departure. | Must | [#1](https://github.com/RobWin/eldoria/issues/1), [#3](https://github.com/RobWin/eldoria/issues/3) |
| FR-004 | Maintain a protected personal settlement with persistent storage, crafting and upgrades; later support modular construction. | Must | [#2](https://github.com/RobWin/eldoria/issues/2) |
| FR-005 | Use server-authoritative item definitions and unique instances, rarity, attributes, ownership, provenance, secured state and trade eligibility. | Must | [#4](https://github.com/RobWin/eldoria/issues/4), [#8](https://github.com/RobWin/eldoria/issues/8) |
| FR-006 | Provide durable repairable gear, limited-use weapons, rechargeable special abilities, arrows, potions, scrolls and runes. Display remaining uses and costs; consume resources only for accepted actions. | Must | [#9](https://github.com/RobWin/eldoria/issues/9) |
| FR-007 | Earn and spend gold through adventure and crafting; define item and currency sources/sinks, repair, salvage and useful professions. No essential progression gate requiring Robux. | Must | [#10](https://github.com/RobWin/eldoria/issues/10), [#11](https://github.com/RobWin/eldoria/issues/11) |
| FR-008 | Trade eligible secured items directly, using earned gold or exchange of items, with mutual confirmation and recoverable transactions. | Should | [#5](https://github.com/RobWin/eldoria/issues/5), [#12](https://github.com/RobWin/eldoria/issues/12), [#13](https://github.com/RobWin/eldoria/issues/13) |
| FR-009 | Buy/sell eligible items through a cross-server gold marketplace with searchable listings, cancellation, escrow and offline settlement. | Should | [#14](https://github.com/RobWin/eldoria/issues/14) |
| FR-010 | Offer clear, optional purchases through native Roblox products, passes and shop. Prioritize cosmetics; any consumable benefits must be fairly balanced with equivalent earnable opportunities. | Should | [#6](https://github.com/RobWin/eldoria/issues/6), [#15](https://github.com/RobWin/eldoria/issues/15), [#16](https://github.com/RobWin/eldoria/issues/16) |
| FR-011 | Enforce applicable user-specific policies and regional restrictions; evaluate Creator Rewards, subscriptions, private servers and Robux transfers without assuming transfers authorize item trading. | Must before enabling applicable products | [#17](https://github.com/RobWin/eldoria/issues/17) |
| FR-012 | Instrument economic and gameplay outcomes and support validated versioned balancing configuration. | Should | [#7](https://github.com/RobWin/eldoria/issues/7), [#19](https://github.com/RobWin/eldoria/issues/19), [#20](https://github.com/RobWin/eldoria/issues/20) |
| FR-013 | Support solo and cooperative play, fair personal loot and optional, explicitly scoped PvP. | Must for solo/coop; could for PvP | [#1](https://github.com/RobWin/eldoria/issues/1) |
| FR-014 | Persist character, equipment, inventory, settlement and expedition state; allow exit at any time and restore a defined safe recovery state. | Must | [#1](https://github.com/RobWin/eldoria/issues/1), [#2](https://github.com/RobWin/eldoria/issues/2), [#3](https://github.com/RobWin/eldoria/issues/3) |

## Quality requirements

| ID | Scenario and measurable response | Delivery |
| --- | --- | --- |
| QR-001 Item conservation | Concurrent collection, crafting, trade, extraction and retries must never duplicate or destroy value outside documented sources/sinks. Zero invariant violations in deterministic tests. | #3, #8–#14 |
| QR-002 Recovery | Inject failure after every durable transaction transition; retry/reconnect converges to one committed or compensated outcome without unauthorized value changes. | #12, #14, #16 |
| QR-003 Purchase integrity | Duplicate receipts, invalid product IDs and failed saves never grant duplicate or unverified entitlements; verified eligible purchases are recoverable. | #16, #17 |
| QR-004 Fairness | A non-paying player completes the core gameplay loop with earnable equipment; no exclusive paid competitive advantage or mandatory purchase. | #4, #6, #15 |
| QR-005 Security | Forged item IDs, invalid quantities, unauthorized storage/trade requests and stale confirmations are rejected by the server; no inventory or currency mutation occurs. | #8–#14 |
| QR-006 Accessibility and performance | Complete the vertical slice on desktop and touch, verify gamepad support and multi-client scenarios; establish device/frame/network baselines before setting numeric targets. | #1, #2, #7 |
| QR-007 Maintainability | A clean checkout restores the managed source; pinned toolchain and CI validate formatting, lint, source inventory and build. Studio-only content is documented; no false claim that a code build is a complete game build. | Engineering foundation |
| QR-008 Configuration safety | Invalid or unavailable balancing config cannot corrupt existing items or transactions; versioned changes can be rolled back and tested deterministically. | #20 |
| QR-009 Privacy | Automated tests use isolated data; analytics excludes sensitive player data; public artifacts contain no secrets, player data or unlicensed material. | #7, #16, #19, #21 |

## Constraints and non-goals

- Roblox-native hosting, Luau and existing partially managed Rojo workflow; Studio remains authority for non-exported world and assets.
- Evaluate official Roblox feature packages and services before custom implementations ([#18](https://github.com/RobWin/eldoria/issues/18)).
- No paid random loot, purchase pressure, offline settlement destruction, Robux-to-gold conversion, or unapproved Robux item exchange.
- No automatic production publishing or testing against production player data.
- No unnecessary external databases, payment providers or infrastructure without an evidenced requirement and reviewed decision.
- Respect current Roblox policies, applicable age/regional restrictions, asset rights and purchase consent.

## Release and verification strategy

1. Preserve and test the existing Greenvale game; deliver prepare/explore/extract/upgrade loop (#1–#3).
2. Establish item identity, lifecycle, gold and crafting fundamentals (#4, #8–#11).
3. Prove transaction safety before enabling direct trade or cross-server marketplace (#5, #12–#14).
4. Evaluate platform capabilities and add approved optional products only after receipt/policy verification (#6, #15–#18).
5. Instrument and balance through isolated simulations and real playtests (#7, #19–#20).
6. Pilot Systems42 documentation and traceability in parallel (#21), subject to an accepted ADR.

Each delivery story has measurable acceptance criteria, test requirements and a Definition of Done. Temporary implementation plans and verified checklists live in GitHub issue comments. Do not mark untested functionality complete. Preserve existing source, place snapshots and migration/rollback paths.


See [quality scenarios](QUALITY-GOALS.md), [solution strategy](SOLUTION-STRATEGY.md) and [issue traceability](REQUIREMENTS-TRACEABILITY.md).
