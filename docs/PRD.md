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
| FR-003 | Prepare, deploy, collect unsecured loot and extract it to secured storage; clearly communicate loss and recovery rules before departure. A run that only gathers resources is a full extraction; no artifact, relic or kill is required. | Must | [#1](https://github.com/RobWin/eldoria/issues/1), [#3](https://github.com/RobWin/eldoria/issues/3) |
| FR-004 | Maintain a protected personal settlement with persistent storage, crafting and upgrades; later support modular construction. | Must | [#2](https://github.com/RobWin/eldoria/issues/2) |
| FR-005 | Use server-authoritative item definitions and unique instances, rarity, attributes, ownership, provenance, secured state and trade eligibility. | Must | [#4](https://github.com/RobWin/eldoria/issues/4), [#8](https://github.com/RobWin/eldoria/issues/8) |
| FR-006 | Provide durable repairable gear, limited-use weapons, rechargeable special abilities, arrows, potions, scrolls and runes. Display remaining uses and costs; consume resources only for accepted actions. | Must | [#9](https://github.com/RobWin/eldoria/issues/9) |
| FR-007 | Earn and spend gold through adventure and crafting; define item and currency sources/sinks, repair, salvage and useful professions. No essential progression gate requiring Robux. | Must | [#10](https://github.com/RobWin/eldoria/issues/10), [#11](https://github.com/RobWin/eldoria/issues/11) |
| FR-008 | Trade eligible secured items directly, using earned gold, bought gold (ADR 0018 amendment 2026-12-25; paid-item policy checks for both players, unverified for earned-only trade) or exchange of items, with mutual confirmation and recoverable transactions. | Should | [#5](https://github.com/RobWin/eldoria/issues/5), [#12](https://github.com/RobWin/eldoria/issues/12), [#13](https://github.com/RobWin/eldoria/issues/13) |
| FR-009 | Buy/sell eligible items through a cross-server gold marketplace with searchable listings, cancellation, escrow and offline settlement. | Should | [#14](https://github.com/RobWin/eldoria/issues/14) |
| FR-010 | Offer clear, optional purchases through native Roblox products, passes and shop. Prioritize cosmetics; any consumable benefits must be fairly balanced with equivalent earnable opportunities. Bought gold (high-priced, so a few hours of play earn more than buying it; rates open) may speed up a player's own upgrades and, as an owner-accepted pay-to-win element, buy combat gear and be used in trade under ADR 0018; relics from runs stay required for strong upgrades and everything stays obtainable by play. | Should | [#6](https://github.com/RobWin/eldoria/issues/6), [#15](https://github.com/RobWin/eldoria/issues/15), [#16](https://github.com/RobWin/eldoria/issues/16) |
| FR-011 | Enforce applicable user-specific policies and regional restrictions; evaluate Creator Rewards, subscriptions, private servers and Robux transfers without assuming transfers authorize item trading. Policy: see [ADR 0018](adr/0018-monetization-policy.md); sales remain disabled. | Must before enabling applicable products | [#17](https://github.com/RobWin/eldoria/issues/17) |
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
| FR-026 | When creating a character, the player shall select Human, Elf, Dwarf or Orc and confirm the choice. | Must | Delivery gap |
| FR-027 | Players shall select supported appearance variants without restricting combat style or profession by race. | Must | [#31](https://github.com/RobWin/eldoria/issues/31), [#32](https://github.com/RobWin/eldoria/issues/32) |
| FR-028 | A new player shall receive clear, dismissible guidance for preparing, gathering, fighting, extracting and using the first reward. | Must | [#1](https://github.com/RobWin/eldoria/issues/1) |
| FR-029 | The world shall contain optional discoverable landmarks with distinct earned rewards and clear environmental cues. | Must | [#1](https://github.com/RobWin/eldoria/issues/1) |
| FR-030 | A melee attack shall apply damage only after authoritative validation of the equipped weapon, timing, target and range. | Must | [#9](https://github.com/RobWin/eldoria/issues/9), [#31](https://github.com/RobWin/eldoria/issues/31), [#40](https://github.com/RobWin/eldoria/issues/40) |
| FR-031 | The server shall validate ranged weapon use and ammunition before resolving the projectile and damage. | Must | [#9](https://github.com/RobWin/eldoria/issues/9), [#33](https://github.com/RobWin/eldoria/issues/33), [#40](https://github.com/RobWin/eldoria/issues/40) |
| FR-032 | Supported enemies shall expose readable attack cues and players shall receive understandable hit, block and damage feedback. | Must | [#1](https://github.com/RobWin/eldoria/issues/1), [#40](https://github.com/RobWin/eldoria/issues/40) |
| FR-033 | Every collected expedition item shall retain its unsecured or secured classification independently of location. | Must | [#3](https://github.com/RobWin/eldoria/issues/3), [#30](https://github.com/RobWin/eldoria/issues/30), [#35](https://github.com/RobWin/eldoria/issues/35) |
| FR-034 | Each expedition shall have one authoritative terminal outcome with disclosed loss rules. | Must | [#3](https://github.com/RobWin/eldoria/issues/3) |
| FR-035 | A returning player shall recover the confirmed character and expedition state under published recovery rules. | Must | [#1](https://github.com/RobWin/eldoria/issues/1), [#3](https://github.com/RobWin/eldoria/issues/3) |
| FR-036 | Players shall deposit and withdraw eligible items in authorized persistent storage. | Must | [#2](https://github.com/RobWin/eldoria/issues/2), [#30](https://github.com/RobWin/eldoria/issues/30) |
| FR-037 | Players shall use earned materials to build or upgrade supported structures in their protected plot. | Should | [#2](https://github.com/RobWin/eldoria/issues/2) |
| FR-038 | Players shall view recipe requirements and craft only when required inputs and output capacity are available. | Must | [#11](https://github.com/RobWin/eldoria/issues/11) |
| FR-039 | Players shall see the current and maximum durability or remaining charges before equipping or using applicable items. | Must | [#9](https://github.com/RobWin/eldoria/issues/9), [#37](https://github.com/RobWin/eldoria/issues/37) |
| FR-040 | Players shall restore eligible equipment through documented earnable materials and costs. | Must | [#9](https://github.com/RobWin/eldoria/issues/9), [#11](https://github.com/RobWin/eldoria/issues/11) |
| FR-041 | Players shall place items only within a permitted grid footprint and rotate eligible items in 90-degree increments. | Must | [#28](https://github.com/RobWin/eldoria/issues/28) |
| FR-042 | Players shall split or merge compatible stackable items within configured stack limits. | Must | [#28](https://github.com/RobWin/eldoria/issues/28) |
| FR-043 | Players shall replace an equipped backpack only if all items can be repacked or explicitly transferred safely. | Must | [#29](https://github.com/RobWin/eldoria/issues/29), [#31](https://github.com/RobWin/eldoria/issues/31) |
| FR-044 | Players shall equip compatible armor and weapons with the correct hand occupancy. | Must | [#31](https://github.com/RobWin/eldoria/issues/31) |
| FR-045 | The visible character shall represent the authoritative equipped items on each supported race. | Must | [#32](https://github.com/RobWin/eldoria/issues/32) |
| FR-046 | A hotbar selection shall refer to an existing owned item or selected spell without creating additional storage. | Must | [#33](https://github.com/RobWin/eldoria/issues/33) |
| FR-047 | Players shall select known spells up to a configured active-slot limit independently of consumable scrolls. | Should | [#34](https://github.com/RobWin/eldoria/issues/34) |
| FR-048 | A spell cast shall consume its configured mana, charge or scroll only after authoritative acceptance. | Should | [#9](https://github.com/RobWin/eldoria/issues/9), [#34](https://github.com/RobWin/eldoria/issues/34) |
| FR-049 | Players shall be able to select, move, rotate, equip, use and transfer items without requiring dragging or hover. | Must | [#36](https://github.com/RobWin/eldoria/issues/36), [#37](https://github.com/RobWin/eldoria/issues/37) |
| FR-050 | A direct trade shall settle only when both participants explicitly confirm the same immutable offer revision. | Should | [#12](https://github.com/RobWin/eldoria/issues/12), [#13](https://github.com/RobWin/eldoria/issues/13) |
| FR-051 | A marketplace listing shall have one authoritative buyer and recoverable settlement even if its seller is offline. | Should | [#12](https://github.com/RobWin/eldoria/issues/12), [#14](https://github.com/RobWin/eldoria/issues/14) |
| FR-052 | Before consent, a purchase shall display its applicable Robux price, exact benefit, duration and usage limits. | Should | [#15](https://github.com/RobWin/eldoria/issues/15), [#17](https://github.com/RobWin/eldoria/issues/17) |
| FR-053 | The system shall grant the documented entitlement only after a verified receipt can be durably processed. | Must | [#16](https://github.com/RobWin/eldoria/issues/16) |
| FR-054 | The system shall distinguish earned currency sources, sinks and transfers in analytics after authoritative commits. | Should | [#19](https://github.com/RobWin/eldoria/issues/19), [#20](https://github.com/RobWin/eldoria/issues/20) |
| FR-055 | The published specification shall support search by gameplay terms, IDs, synonyms and meaningful topic tags using native Systems42 search. | Must | [#21](https://github.com/RobWin/eldoria/issues/21), [#39](https://github.com/RobWin/eldoria/issues/39) |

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
| QR-015 First-session comprehension | Proposed: at least 8 of 10 complete; median completion within 20 minutes; record abandonment reasons. | #1 |
| QR-016 Responsive combat feedback | Proposed: local feedback p95 at most 100 ms and authoritative result p95 at most 300 ms in the defined test; measure before setting release commitments. | #9, #31, #40 |
| QR-017 Playable client frame rate | Proposed: at least 30 FPS for 95% of sampled one-second intervals; record memory and device model. | #7, #32, #39 |
| QR-018 Durable recovery of confirmed progress | Zero loss of acknowledged secured items and zero duplicate grants across all defined recovery cases. | #3, #12, #16, #30 |
| QR-019 Safe free-player progression | Zero mandatory Robux gates and zero exclusive paid competitive capabilities in reviewed catalog and tests. | #6, #15, #17 |
| QR-020 Discoverable published requirements | All expected topic tags and alias groups present; proposed 9 of 10 representative search queries have relevant results among top five. | #21, #39 |
| QR-021 Prevent unsafe inventory and trade commands | Zero unauthorized changes across all specified negative cases; document rate-limit configuration and test rejection. | #12, #28, #30, #31 |
| QR-022 Release gameplay resources deterministically | Zero remaining owned registrations or active tasks after each of 100 deterministic lifecycle repetitions; capture engine memory trend separately. | #39, #40 |
| QR-023 Extend content without duplicating gameplay rules | Representative valid entries require no changes to core rule algorithms; all defined duplicate-ID, invalid-value and missing-reference fixtures fail validation. | #8, #27, #32, #39 |
| QR-024 Bound simulation work under load | No execution exceeds configured per-step work/catch-up limit in deterministic tests; record server frame time and queue depth under named load before setting numerical release budget. | #1, #39, #40 |
| QR-025 Reconcile replicated views after network disruption | All defined revision/reconnect cases converge to server state; zero duplicate items or unauthorized private data exposure. | #30, #33, #36, #39 |

## Constraints and non-goals

- Roblox-native hosting, Luau and existing partially managed Rojo workflow; Studio remains authority for non-exported world and assets.
- New gameplay follows the [game architecture guardrails](GAME-ARCHITECTURE-PATTERNS.md) and reviewed ADRs. One authoritative mutation owner per capability; no mandatory external gameplay framework, ECS or custom netcode.
- Evaluate native Roblox services, official packages and existing tested libraries before custom implementations; follow the [reuse strategy](REUSE-STRATEGY.md) and avoid overlapping authorities ([#18](https://github.com/RobWin/eldoria/issues/18)).
- No paid random loot, purchase pressure, offline settlement destruction, or unapproved Robux item exchange. Robux-to-gold is allowed one way only, as separately tracked bought gold ([ADR 0018](adr/0018-monetization-policy.md), amendment 2026-12-25): never converted back, no Robux-priced player listings or real-money trade, no paid random items. Owner (2026-12-25): bought gold may also be used in player trade and the marketplace and may buy combat gear; some pay-to-win is accepted. Paid-item policy checks apply to both players (proposal, unverified). Sales, trading and the market stay disabled.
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


FR-026–055 refine existing product features into individually verifiable requirements; their acceptance criteria and parent/goal links are in the [Systems42 wiki](../sys42/spec/index.md). Numeric targets are proposed until review and measurement.
