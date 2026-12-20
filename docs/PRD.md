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
| FR-015 | Preserve existing ownership while extending item definitions with positive integer width/height, rotation, stack limits, equipment compatibility and optional mass. Migrate count-based inventories and tool representations exactly once; retain overflow in recoverable storage. | Must | [#27](https://github.com/RobWin/eldoria/issues/27) |
| FR-016 | Place, move, rotate, split, merge and auto-place items in a bounded rectangular grid; reject overlap, invalid stacks and out-of-bounds without mutation. Auto-place deterministically. | Must | [#28](https://github.com/RobWin/eldoria/issues/28) |
| FR-017 | Carry a base pouch and equip backpacks with distinct grid sizes. Swap bags atomically or reject if contents cannot be safely repacked/transferred. No arbitrary nesting in MVP. | Must | [#29](https://github.com/RobWin/eldoria/issues/29) |
| FR-018 | Move items between owned containers, loot sources and authorized settlement storage with stable identity, capacity checks and replay-safe claims. Preserve secured status independently of location. | Must | [#30](https://github.com/RobWin/eldoria/issues/30) |
| FR-019 | Support typed head/chest/legs/hands/feet, main/off hand, back/belt, neck/rings/trinket/quiver slots. Enforce hand occupancy and compatibility; swap atomically and derive stats from actual gear. No race/class locks. | Must | [#31](https://github.com/RobWin/eldoria/issues/31) |
| FR-020 | Reflect equipped armor, weapons, shields and backpacks on the four race models; update on respawn and unequip without duplicate attachments or significant clipping. | Must | [#32](https://github.com/RobWin/eldoria/issues/32) |
| FR-021 | Provide configurable hotbar references without extra storage; validate owned gear and selected actions before deployment. Loadout templates refer to existing items, not copies; respect expedition risk and recovery. | Must | [#33](https://github.com/RobWin/eldoria/issues/33), [#35](https://github.com/RobWin/eldoria/issues/35) |
| FR-022 | Distinguish permanently learned spells from bounded active loadouts, mana, consumable scrolls and rechargeable abilities. Use authoritative accepted-action charge rules. | Should | [#34](https://github.com/RobWin/eldoria/issues/34) |
| FR-023 | Show grid, character preview, item sizes, stack counts, comparison, durability/charges and secured/trade status. Support drag and non-drag actions, sorting, quick transfers and clear server-rejection feedback on desktop, touch and gamepad. | Must | [#36](https://github.com/RobWin/eldoria/issues/36), [#37](https://github.com/RobWin/eldoria/issues/37) |
| FR-024 | Evaluate optional total carried/equipped mass, configurable encumbrance and category-specific bags after the core grid experience is verified. Adopt only with evidence of enjoyable choices; no paid-only essential capacity. | Could | [#38](https://github.com/RobWin/eldoria/issues/38) |
| FR-025 | Provide a reproducible developer workflow to assess and adopt reusable Roblox components, execute deterministic regression tests against actual Eldoria source, build isolated engine test places, and trace verified results to requirements and issues. Keep one authoritative implementation per gameplay capability; prototype candidates before production adoption. | Must (engineering enabler) | [#18](https://github.com/RobWin/eldoria/issues/18), [#39](https://github.com/RobWin/eldoria/issues/39), [#40](https://github.com/RobWin/eldoria/issues/40) |

## Quality requirements

| ID | Scenario and measurable response | Delivery |
| --- | --- | --- |
| QR-001 Item conservation | Concurrent collection, crafting, trade, extraction and retries must never duplicate or destroy value outside documented sources/sinks. Zero invariant violations in deterministic tests. | #3, #8–#14 |
| QR-002 Recovery | Inject failure after every durable transaction transition; retry/reconnect converges to one committed or compensated outcome without unauthorized value changes. | #12, #14, #16 |
| QR-003 Purchase integrity | Duplicate receipts, invalid product IDs and failed saves never grant duplicate or unverified entitlements; verified eligible purchases are recoverable. | #16, #17 |
| QR-004 Fairness | A non-paying player completes the core gameplay loop with earnable equipment; no exclusive paid competitive advantage or mandatory purchase. | #4, #6, #15 |
| QR-005 Security | Forged item IDs, invalid quantities, unauthorized storage/trade requests and stale confirmations are rejected by the server; no inventory or currency mutation occurs. | #8–#14 |
| QR-006 Accessibility and performance | Complete the vertical slice on desktop and touch, verify gamepad support and multi-client scenarios; establish device/frame/network baselines before setting numeric targets. | #1, #2, #7 |
| QR-007 Maintainability | A clean checkout restores the managed source; pinned toolchain and CI validate formatting, lint, source compilation, portable type contracts, real-source unit tests, source inventory and code/test-place builds. Studio-only content is documented; no false claim that a code build is a complete game build. | Engineering foundation |
| QR-008 Configuration safety | Invalid or unavailable balancing config cannot corrupt existing items or transactions; versioned changes can be rolled back and tested deterministically. | #20 |
| QR-009 Privacy | Automated tests use isolated data; analytics excludes sensitive player data; public artifacts contain no secrets, player data or unlicensed material. | #7, #16, #19, #21 |
| QR-010 Preserve inventory invariants and atomic swaps | Zero overlap, out-of-bounds, duplicate identity, unintended loss or partial swap across deterministic and seeded tests. | #24, #27, #28, #29, #30, #31, #35, #36 |
| QR-011 Keep equipment visuals and actions consistent | All required armor/weapon/backpack examples match state across four races; zero duplicate visuals and invalid actions; screenshot matrix reviewed. | #25, #31, #32, #33, #34, #37 |
| QR-012 Make inventory interaction accessible and understandable | All essential scenarios completable without drag/hover; record device performance and task completion baseline; no paid-only capacity requirement. | #26, #36, #37, #38 |
| QR-013 Adopt dependencies with reproducible evidence | 100% of adopted runtime dependencies have a reviewed decision, immutable version/lock and passing applicable integration tests; no competing authority. | #18, #39, #40 |
| QR-014 Verify gameplay changes with reproducible tests | Zero failed mandatory checks and zero skipped baseline cases; failures cause nonzero exit; no claim of engine or multiplayer success without executed evidence. | #18, #39, #40 |

## Constraints and non-goals

- Roblox-native hosting, Luau and existing partially managed Rojo workflow; Studio remains authority for non-exported world and assets.
- Evaluate native Roblox services, official packages and existing tested libraries before custom implementations; follow the [reuse strategy](REUSE-STRATEGY.md) and avoid overlapping authorities ([#18](https://github.com/RobWin/eldoria/issues/18)).
- No paid random loot, purchase pressure, offline settlement destruction, Robux-to-gold conversion, or unapproved Robux item exchange.
- No automatic production publishing or testing against production player data.
- No unnecessary external databases, payment providers or infrastructure without an evidenced requirement and reviewed decision.
- Respect current Roblox policies, applicable age/regional restrictions, asset rights and purchase consent.

## Release and verification strategy

0. Complete the P0 reuse/verification gates (#18/#39/#40); adopt only evidence-backed dependencies, without delaying independent fixes.
1. Preserve and test the existing Greenvale game; deliver prepare/explore/extract/upgrade loop (#1–#3).
2. Establish item identity (#8/#27), spatial inventory (#24/#28–#30), equipment and accessible UI (#25/#26), then lifecycle, gold and crafting fundamentals (#4, #9–#11). Add spells and optional carrying weight after the core loop is verified.
3. Prove transaction safety before enabling direct trade or cross-server marketplace (#5, #12–#14).
4. Evaluate platform capabilities and add approved optional products only after receipt/policy verification (#6, #15–#18).
5. Instrument and balance through isolated simulations and real playtests (#7, #19–#20).
6. Pilot Systems42 documentation and traceability in parallel (#21), subject to an accepted ADR.

Each delivery story has measurable acceptance criteria, test requirements and a Definition of Done. Temporary implementation plans and verified checklists live in GitHub issue comments. Do not mark untested functionality complete. Preserve existing source, place snapshots and migration/rollback paths.


See [quality scenarios](QUALITY-GOALS.md), [solution strategy](SOLUTION-STRATEGY.md) and [issue traceability](REQUIREMENTS-TRACEABILITY.md).


See [Inventory and equipment design](INVENTORY-DESIGN.md).


See [reuse strategy](REUSE-STRATEGY.md), [test strategy](TEST-STRATEGY.md) and [SOL-010](SOLUTION-STRATEGY.md#sol-010).
