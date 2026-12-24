# Surprises concept: discoveries for the four realms

Status: design proposal for owner review, 2026-12-22. Numbers are starting hypotheses to be playtested **[assumed]**.
Companion files: `SURPRISES-MANIFEST-<realm>.json` (per-site assignment of the 90 discovery sites), `tools/gen/surprise_manifest.py` (regenerates them), Blender pieces `assets/source/env-surprise-*.blend` (see section 6). Realm geometry and discovery coordinates come from `docs/maps/<realm>.json`; extraction rules from `docs/EXTRACTION-MAP-DESIGN.md`.

Today the 90 discovery sites per map are marker-only placeholders with six to eight base kinds each (Shrine, Burial mound, ...), all tier 1. This concept keeps every site where it is and gives each one a **distinct archetype** with an interaction, a risk-reward profile and a kit-piece list, so a player who walks 300 studs off the road finds something worth the detour, and never finds the same thing twice in a row.

## 1. Principles

1. **A silhouette from afar, a decision up close.** Every site has a readable shape at 150+ studs (chapel gable, ribcage, canopy deck, smoke column) and one decision (open it, light it, take it, leave it).
2. **Not just loot boxes.** Of every ten sites about four are puzzles/choices, three are fights or ambushes, three are plain caches with a twist (hidden entrance, key, timer).
3. **Risk scales with distance to the core, not with distance from the spawn.** Sites near a spawn are safe tier 1; tier 3 sites sit toward the realm core and never within 4,000 studs of a spawn in the generated manifests.
4. **Server decides everything durable.** Clients send intent (interact, pull lever, choose offering). The server validates range, cooldown, ownership and revision, rolls loot with a per-raid seed, owns puzzle state and door state, and never trusts client hit results. Presentation (light beams, door animation, particles) is client-side from replicated attributes (AGENTS.md; ADR-0004..0015).
5. **Cross-site hooks.** Keys, tokens and notes found at one site open another, and the extraction keys of `EXTRACTION-MAP-DESIGN.md` (ferry token, silverleaf key, cart key, lava ferry token) can drop from tier 2-3 surprises.
6. **Reuse first.** Archetypes are built from existing kits (modular, Greenvale, Silverwood, Ironpeak, Ashlands, vegetation, mountain) plus the 71 new `env-surprise-*` pieces. Nothing here needs a new framework: one `DiscoverySite` handler reads tags/attributes and dispatches on `Archetype`.

## 2. Marker and data schema (server reads, realm session places)

Placed as invisible anchored parts under `Workspace/_Landscape/Markers/Discovery` (already used by the realm builds), CollectionService tags + attributes. `DesignOnly` parts are deleted or hidden at runtime and carry editor-only notes.

| Tag | Attributes | Purpose |
|---|---|---|
| `DiscoverySite` | `SiteId` (e.g. `HUM-DS12`), `Archetype` (e.g. `HUM-03`), `Variant` (`A`..), `Tier` 1-3, `Risk` 0-3, `Seed` (int) | root marker, one per site; manifest fills all of it |
| `LootContainer` | `Tier`, `Type` (chest/stash/corpse/crate/sack), `RoomId`, `Locked` (bool), `Hidden` (bool) | existing marker kind; loot table chosen server-side by `Tier` + archetype |
| `KeyRequired` | `KeyId` (stable definition id), `Consume` (bool) | door/chest that needs a key item; key dropped elsewhere |
| `IllusionWall` | `RevealBy` (`Interact`/`Lever`/`Time`/`Item`), `Radius` | wall that is non-collidable once revealed; reveal state is server-owned |
| `PuzzleNode` | `PuzzleId`, `Role` (`Input`/`Output`/`Reset`), `Order` (int), `Group` | rune/light/lever node; server holds the solved state per raid and per squad |
| `MiniBossSpawn` | `NpcDef`, `Tier`, `Leash`, `Respawn` (always false) | lair guardian; spawn on first approach (Radius) not at round start |
| `AmbushTrigger` | `Radius`, `NpcDef`, `Count`, `Delay`, `Once` | NPC wave when a player enters or touches a trigger object |
| `TrapZone` | `Kind` (`Spike`/`Rockfall`/`Poison`/`Fire`/`Cold`), `ArmDelay`, `Damage`, `Reset` | server-side timed hazard, never client damage |
| `ChoicePrompt` | `ChoiceId`, `Options` (e.g. `Offer,Take,Leave`), `Cooldown` | risk-reward interaction; outcome rolled server-side |
| `TimedWindow` | `OpenAtSec`, `CloseAtSec` or `NightOnly`/`TideCycle` | access window tied to the zone-mood clock |
| `LoreNote` | `LoreId` | readable note/inscription; no gameplay state, only a seen flag |
| `EventZone` | `EventId`, `Radius` | local cold/lava/storm hazard volume |
| `DesignOnly` | `Note` | marker with no runtime behaviour |

Idempotency: one accepted interaction consumes cost and rolls reward once (scoped idempotency key `SiteId + RaidId + PlayerOrSquadId + ActionId`); a replayed or rejected request cannot mutate anything. Containers are per-raid instances, not world state; nothing here depends on profile persistence (#12).

## 3. Reward and risk scale

| Tier | Where | Reward | Typical risk |
|---|---|---|---|
| 1 | outer ring, near spawns and roads | consumables, common materials, one coin purse | none to light (a trap you can see, a 2-3 NPC ambush) |
| 2 | middle ring | uncommon gear, extraction hint/key piece, recipes | puzzle, timed window, 4-6 NPC ambush, hazardous approach |
| 3 | toward the core, off-road | rare gear, extraction key, boss-adjacent loot | mini-boss, multi-stage puzzle with penalty, lethal trap with warning |

Risk (0-3) in the manifest: 0 safe discovery, 1 minor, 2 a real fight or a punishing mistake, 3 lethal for an unprepared solo player. Tier 3 adds +1 risk.

## 4. Placement rules

1. **Positions are fixed** (the 90 seeded discovery coordinates of `<realm>.json`). Realm sessions place the archetype at the existing position; the only moves allowed are listed below.
2. **Spacing:** all 90 sites in all four generated manifests are at least 560 studs apart (`nearestSite`), so a site is never visible from another's silhouette except for towers/canopy decks; keep it so after terrain snapping (do not move a site more than 150 studs; the manifest flags `spacingWarning` under 400).
3. **Distribution of tiers:** 45 tier 1 (50%), 30 tier 2 (33%), 15 tier 3 (17%) per realm, ranked by distance to the realm core (T3 core POI of the map) with a penalty near spawns (`dSpawn` in the manifest). Result: no tier 3 within 4,100 studs of a spawn.
4. **Archetype from base kind:** each base kind (e.g. `Burial mound`) maps to 1-3 archetypes; the assignment fills the least-used archetype first, hardest sites first, so rare archetypes (wight barrow, crystal vault) land on tier 3. Variant letters are hash-seeded and stable.
5. **Waterfall conversions:** the nearest unassigned site to every waterfall/lavafall becomes a *Waterfall Grotto* (secret chamber behind the fall). The manifest lists `conversion.fallX/fallZ`; the realm session moves the site to the base of the fall (and builds the fall). Distances to the current site range from 125 to 1,350 studs; if the fall is not built yet, keep the original site and use the grotto marker later.
6. **Terrain `snap` hint** per site: `coast` (shipwreck: nearest shoreline), `cliff` (cave/mine mouths: on a slope of 25-45 degrees), `snow`, `lava` (within 80 studs of a lava edge, never inside it), `forest`, `road` (within 60 studs of a road, wayshrine/ambush), `open`/`flat` (flat 40x40 studs pad), `hill` (summit or shoulder), `waterfall`. A site that cannot satisfy its snap within 150 studs falls back to `DesignOnly` and is logged; do not silently drop it.
7. **Not visible from the main road** for tier 2-3 (EXTRACTION-MAP-DESIGN section 3); tier 1 may stand within sight of a road as a lure.
8. **Cover and escape:** every interior has at least two exits or one exit plus a hiding spot within 15 studs; dead ends are only for tier 3 vaults and are flagged `Risk>=2`.
9. **Streaming:** each piece is under 64 studs per module; sites are visible markers always, geometry streams in.
10. **Spreading 90 per map:** per 1,600-stud cell (5x5 grid) the manifest averages 3.6 sites; any cell with more than 6 sites should demote the extras to tier 1 stashes. Check with `scripts` of the realm session, not by hand.

## 5. Catalogue per realm

Counts are the number of the 90 sites assigned in the manifests (`docs/maps/SURPRISES-MANIFEST-<realm>.json`). `K` columns name the pieces from section 6; `+existing` names reused kits. Interaction lists the server data needed in addition to `DiscoverySite`.

### 5.1 Humans (Greenvale): 11 site archetypes + 3 roaming events

| ID (sites) | Name | Silhouette from afar | Interior / nook layout | Interaction and data | Reward / risk | Kit pieces | Variants |
|---|---|---|---|---|---|---|---|
| HUM-01 (8) | Offering chapel | roofless chapel, bell gable | nave, altar, side crypt stair behind altar | `ChoicePrompt` Offer/Take/Leave; Take = curse debuff + better loot; `LootContainer` in crypt (`Hidden`) | T1-3, risk 1 | hum-ruin-chapel, hum-wayshrine, hum-reliquary; +existing greenvale wall-ruin, sunken-abbey arches | A bell gable, B roofless nave, C crypt below altar |
| HUM-02 (6) | Coin wayshrine | small roadside stone shrine with votive flames | one niche | `ChoicePrompt` coin toss: blessing buff or ambush (`AmbushTrigger` 2-3 bandits) | T1-2, risk 1 | hum-wayshrine | A road, B hilltop, C by water |
| HUM-03 (9) | Barrow crypt | grass mound with dark door and standing lintel | stairs down, antechamber, 2 burial niches, sealed inner door | tier 1: open dig; tier 2: `KeyRequired` inner door; tier 3: `MiniBossSpawn` barrow wight, `Respawn=false` | T2 grave goods, T3 wight hoard, risk 2 | hum-crypt-entrance; +existing modular stair/door, greenvale rocks | A open dig, B sealed door, C wight lair |
| HUM-04 (4) | Giant's bones | white ribcage arching 15 studs over grass | hollow under the skull, hiding place | `LootContainer` under skull; roaming wolf patrol nearby (`AmbushTrigger` optional) | T1-2, risk 1 | hum-giant-ribcage | A ribcage, B skull hollow |
| HUM-05 (13) | Wreck | tilted hull and broken mast on the shore | cargo hold, captain's cabin, flooded lower deck | variant B `TimedWindow` tide: lower hold open only at low tide; variant C `KeyRequired` smuggler hold | T1-3, risk 1 | hum-shipwreck | A beached, B reef (tide), C smuggler hold |
| HUM-06 (11) | Moonstone circle | ring of 5-7 standing stones with lintels | central rune dais | `PuzzleNode` x3 `Order` 1-3: touch stones in moon order shown on the dais; wrong order = stones darken, 60 s lock, `TrapZone` Fire on tier 3 | T2 stash when solved, risk 0 | hum-standing-stones, hum-rune-dais | A 5-stone, B 7 with lintel, C dais only |
| HUM-07 (10) | Hermit's hut | single smoke column over a mossy hut | one room, root cellar | `Npc` hermit: trade, riddle (`ChoicePrompt`) for a key; variant C poisoner: bait stew `TrapZone` Poison | recipes, key, potions; risk 1 (C: 2) | hum-hermit-hut; +existing greenvale fence, log, bush | A herbalist, B riddle keeper, C poisoner |
| HUM-08 (9) | Hidden cellar | none: a pile of barrels and a hay stack | stairs, storeroom, back vault | `IllusionWall` `RevealBy=Interact` on barrel; variant C `KeyRequired` vault; `LootContainer` x2 | T1-3, risk 1 | hum-cellar-hatch, hum-ornate-chest | A illusion wall, B trapdoor under hay, C key vault |
| HUM-09 (11) | Well descent | stone well ring with a tiled roof | rope shaft, side tunnel, flooded cistern | `Descent` (ladder interact); variant B lever drains cistern (`PuzzleNode` Lever, `Output`=gate) | T1 coins, T2 chest, risk 1 | hum-old-well | A dry side tunnel, B flooded cistern, C collapsed shaft |
| HUM-10 (7) | Bandit camp | two watch platforms, cloth tents, smoke | camp ring with chest, cage; boss tent | `AmbushTrigger` on approach (lookout horn), `MiniBossSpawn` variant C boss, cage variant B needs `KeyRequired` | T1-3 camp chest, risk 2 | hum-bandit-watch; +existing ashlands/greenvale fence, modular tents | A lookout, B prisoner cage, C boss camp |
| HUM-11 (2) | Waterfall grotto | silver sheet of water with a dark ledge | cave behind the fall, shrine and chest | `Hidden` (`IllusionWall` Reveal by walking through the fall), chest | T2, risk 0 | hum-crypt-entrance, hum-wayshrine | A behind the falls |

Roaming events (`EventZone`/scheduler, not sites): **Merchant caravan** (rare trader on a road loop, 8 min), **Ghost patrol** (night, along old roads), **Marsh fog bank**.

### 5.2 Elves (Silverwood): 9 site archetypes + 3 roaming events

| ID (sites) | Name | Silhouette | Layout | Interaction and data | Reward / risk | Kit pieces | Variants |
|---|---|---|---|---|---|---|---|
| ELF-01 (10) | Hollow tree hideout | giant trunk with a glowing door slit | circular room, spiral stair to crown | `LootContainer`; variant C `TrapZone` sap | T1-2, risk 1 | elf-hollow-tree-door | A trunk door, B spiral stair, C sap trap |
| ELF-02 (12) | Canopy platform cache | wooden deck high in the crown, rope ladder | one or two decks with rope bridge | `SkyPlatform` (climb interact), `LootContainer`; variant C sniper nest `AmbushTrigger` | T2, risk 2 (fall damage is physics, not scripted) | elf-canopy-platform, elf-rope-bridge; +existing silverwood platforms | A single, B two decks, C sniper nest |
| ELF-03 (14) | Glowing grotto | blue-green glow in a cliff | crystal hollow, narrow gallery | variant B `PuzzleNode` resonance (strike 3 crystals in sound order); variant C spore vent `TrapZone` Poison | T1 crystals, T2 relic, risk 1 | elf-glow-cave-mouth | A hollow, B resonance, C spore vent |
| ELF-04 (2) | Crystal vault | cliff face with a carved crystal door | vault room | `KeyRequired` (3 crystals or silverleaf key) | T3 vault chest, risk 2 | elf-crystal-vault-door | A 3-crystal, B silverleaf key |
| ELF-05 (13) | Moon shrine | white shrine with a pool | pool and altar | variant A `TimedWindow NightOnly`; B `ChoicePrompt` moon-pool offering | blessing, T2, risk 1 | elf-moon-shrine | A night reveal, B offering, C ruined |
| ELF-06 (12) | Fairy ring | ring of mushrooms or stones, motes | circle | `ChoicePrompt` step in: stash or sprite ambush or short `Teleport` to a sibling ring | gamble, risk 1 | elf-fairy-ring | A mushroom, B stone, C bloom |
| ELF-07 (16) | Spirit grove warden | stag statue between white trees | clearing, root portal arch | A blessing `ChoicePrompt`; B root portal link (paired `LinkedSite` attribute); C `MiniBossSpawn` grove warden | T1 blessing, T3 hoard, risk 2 | elf-spirit-totem, elf-root-portal | A stag, B root portal, C warden |
| ELF-08 (8) | Moon arch ruin | broken arch with vines | beam target niche | `PuzzleNode`: rotate mirror stones so moon beam hits niche; client shows beam from server state | T2 cache, risk 0 | elf-ruined-moon-arch | A beam puzzle, B hidden niche, C broken |
| ELF-09 (3) | Waterfall grotto | silver falls | cave behind fall | `Hidden` + chest | T2, risk 0 | elf-glow-cave-mouth, elf-moon-shrine | A behind the falls |

Events: **Will-o'-wisp trail** (temporary cache or ambush), **White stag** (killing it curses), **Mist tide**.

### 5.3 Dwarves (Ironpeak): 8 site archetypes + 3 roaming events

| ID (sites) | Name | Silhouette | Layout | Interaction and data | Reward / risk | Kit pieces | Variants |
|---|---|---|---|---|---|---|---|
| DWA-01 (12) | Collapsed mine | timber frame in a rubble slope | clear a path, tunnel, ore room | `Interact` clear rubble (3 s hold, server timer); variant C `TrapZone` Rockfall on loot take | T1-2, risk 2 | dwa-mine-shaft-entrance, dwa-collapsed-rubble; +existing ironpeak mine | A clear rubble, B side tunnel, C cave-in |
| DWA-02 (14) | Frozen wreck | timber longship hull locked in ice | hold, bridge | `LootContainer`; `EventZone` Cold damage outside shelter in C | T2, risk 1 | dwa-frozen-wreck | A longship, B ice-locked hull, C blizzard |
| DWA-03 (14) | Rune stone gate | tall rune stone with glow | three rune plinths, hidden door | `PuzzleNode` x3: repeat the rune order seen on the stone; B opens `KeyRequired` vault door | T2-3, risk 0 | dwa-rune-stone, dwa-vault-door, dwa-rune-chest, dwa-vault-hoard | A sequence, B hidden vault, C echo timed |
| DWA-04 (10) | Cliff hut | hut on a ledge | one room | `Npc` prospector trade, map note; ledge route | T1, risk 1 | dwa-cliff-hut | A prospector, B ledge, C abandoned |
| DWA-05 (11) | Abandoned forge | cold chimney and anvil ring | forge pit, bellows, cellar | `Interact` relight forge (needs fuel item) for a crafted reward; C `MiniBossSpawn` ember golem | T2-3, risk 2 | dwa-forge-ruin, dwa-vent-face | A relight, B embers, C golem |
| DWA-06 (17) | Ore outcrop | glittering vein on a cliff | outcrop, cart on rails | `Harvest` node (server timer, tool item); B cart `Lever` rolls it down; C guards | T1-2 ore, risk 1 | dwa-ore-outcrop, dwa-mine-cart, dwa-ore-crates | A vein, B cart, C guarded |
| DWA-07 (9) | Ice cave | blue ice mouth | slick gallery | `TrapZone` Cold/ice slip (physics), C `MiniBossSpawn` frost beast | T2, risk 2 | dwa-ice-cave-mouth | A hollow, B slick gallery, C beast |
| DWA-08 (3) | Waterfall grotto | frozen falls | cave behind | `Hidden` + chest | T2 | dwa-ice-cave-mouth, dwa-vault-door | A behind the falls |

Events: **Avalanche**, **Runaway ore cart**, **Blizzard**.

### 5.4 Orcs (Ashlands): 8 site archetypes + 3 roaming events

| ID (sites) | Name | Silhouette | Layout | Interaction and data | Reward / risk | Kit pieces | Variants |
|---|---|---|---|---|---|---|---|
| ORC-01 (10) | Fire altar | brazier on a skull altar | stone ring | `ChoicePrompt` blood offering / brazier trial (stand in heat 5 s, `TrapZone` Fire) | relic vs curse, risk 1 | orc-fire-altar | A blood, B brazier, C war altar |
| ORC-02 (17) | Skull totem | pole of skulls | none | A warding (safe), B `AmbushTrigger` when disturbed, C skull gate (two totems form a gate) | T1 trophies, risk 1 | orc-skull-totem, orc-giant-skull; +existing war-gate, bone-spike-fence | A ward, B ambush, C skull gate |
| ORC-03 (16) | Obsidian spire cache | ring of black shards | cache at the base | B `EventZone` lava surge timer, `PuzzleNode` charge shards in order | T2, risk 2 | orc-obsidian-ring; +existing obsidian-spire/shards | A ring, B surge climb, C core crystal |
| ORC-04 (9) | Bone pit | rib ring around a pit | descent ramp, bone hoard | `Descent`, C `MiniBossSpawn` pit lord | T2-3, risk 2 | orc-bone-pit | A rib ring, B pit, C lord |
| ORC-05 (10) | Raider stash | hide tent with crates | tent | `TrapZone` on stash B; C patrol returns (`TimedWindow` NPC patrol re-enters) | T1-2, risk 1 | orc-raider-tent, orc-forge-pit, orc-prison-cage; +existing hide-tent | A tent, B trapped, C patrol |
| ORC-06 (15) | Burnt wagon ambush | charred wagon on the road | wreck | `AmbushTrigger` on loot; salvage drops | T1, risk 1 | orc-burnt-wagon | A caravan, B ambush, C salvage |
| ORC-07 (11) | Ash cave lair | jaw-bone gate in a basalt cliff | geyser tunnel, vault | `TrapZone` Fire geysers on timer; C `MiniBossSpawn` | T2-3, risk 2 | orc-ash-cave-mouth | A geysers, B vault, C lair |
| ORC-08 (2) | Lavafall grotto | glowing fall | cave behind | `Hidden` + chest | T2 | orc-ash-cave-mouth, orc-fire-altar | A behind the lavafall |

Events: **Ash storm** (closes outer ring), **Roaming warband** (banner token), **Lava surge**.

## 6. Kit pieces (Blender, built for the four families)

Each piece is one asset id `env-surprise-<realm3>-<name>`: `hum`, `elf`, `dwa`, `orc`. Built headless by `tools/gen/surprises.py` from `tools/gen/common.py` and the realm palettes (greenvale, silverwood, ironpeak, ashlands), authored in metres then scaled to studs (1 unit = 1 stud) like the Greenvale hero kit, one MOD per module, collision proxies in a sibling collection, no uploads. Status of each piece (built, previews, validated) is recorded in `assets/reports/<id>.build.json` and `assets/specs/<id>.json`; `SURPRISES-ASSETS.md` lists the final table.

Priority list for realm sessions (build and place in this order):

1. Hidden cellar, barrow crypt, well descent (humans, enterable, loot containers).
2. Canopy platform cache, glowing grotto, hollow tree hideout (elves, vertical play).
3. Collapsed mine, rune stone gate, abandoned forge (dwarves, mountains).
4. Skull totem, bone pit, ash cave lair (orcs).
5. Puzzles (moonstone circle, moon arch, rune stone) after the first four rows work with plain caches.
6. Mini-boss lairs (wight barrow, grove warden, ember golem, pit lord) once NPC definitions exist.
7. Waterfall grottos after falls are built; roaming events with the zone-mood event scheduler.

## 7. Open questions for the owner

- Do puzzles reset per squad or per raid (default here: per raid, per squad solved state)?
- Is curse/blessing a new buff system or only loot-table modifiers (default: loot-table modifier + a temporary stat effect from the effect module of #18/#40)?
- Mini-boss NPC definitions and key/token economy are not designed yet (EXTRACTION-MAP-DESIGN section 6); the manifest only reserves `MiniBossSpawn`/`KeyRequired` slots.
- Upload approval for the 71 pieces (test place only) is required before any Studio import.

## 8. Lore audit (binding: `LORE-RULEBOOK.md`)

All archetypes, variants and kit pieces were checked against the rulebook's global rules and the 10-point checklist. Findings and fixes (2026-12-22):

| Finding | Where | Fix |
|---|---|---|
| Airship (machinery, balloon, engine drums) | DWA-02 concept, manifest variant A, piece `dwa-frozen-wreck` | Now a timber **longship** locked in ice: clinker strakes, prow post, mast stump, shields, no machinery |
| Wheel-and-spoke vault door (reads as a ship hatch / mechanical) | `dwa-vault-door` | Stone door in a stepped frame with rune bands, bronze lock plates; no wheel, no spokes |
| Free-standing chimney on the forge ruin (rule: smoke only from vents cut into the mountain) | `dwa-forge-ruin` | Flue runs into the rock behind the wall; smoke source is the new `dwa-vent-face` |
| Steel rails and iron cart body | `dwa-mine-cart` | Timber rails with iron straps, timber cart with iron bands (ore carts on wooden track) |
| Rope bridge for elves | `elf-rope-bridge` | Kept as a plank walkway with rope rails between talans (rope ladders and flets have Lothlorien precedent); rulebook lists timber/stone bridges, so a realm session may swap in a timber span |
| Glowing materials | all `_glow` palette keys | Only flame amber, rune cyan (dwarves), moonstone/teal (elves, magic). Emissive faces carry the `_Neon` material suffix so Studio can mask them; nothing electric-looking |
| Orc "clean or symmetric" risk | `orc-fire-altar`, `orc-obsidian-ring` | Rings use seeded irregular heights/tilt; flagged for review in Studio (items 3 and 10 of the checklist) |
| Lighthouse | none of these pieces; humans POI "Lighthouse Point" belongs to the realm session | If rebuilt: stone fire-beacon tower with an open brazier on top, no glass lantern room, no stripes (rulebook) |
| Lettering | rune bands, plaques | Rune-style dashes only, no text |

Result: all 71 pieces pass checklist items 1-3, 5-7 and 9 by construction; items 4 (precedent), 8 (palette) and 10 (wear) need a visual review in Studio.

## 9. Dwarf mountain fortress kit (Erebor / Moria / Iron Hills inspiration, own designs)

Owner direction: fortresses built into mountains. The kit gives the dwarf realm landmark builders carved-in-the-rock pieces that complement the older Ironpeak kit (`ENV-301..310`, metre scale, smaller). New ids are `env-surprise-dwa-*`; every extent is under 64 studs so pieces stream and chain; landmarks have a LOD1.

Silhouette rules: vertical, monumental, stepped ledges (pyramid), heavy rectilinear forms, few large forms plus high-contrast accents (rune cyan, forge amber, bronze), a hard line where the carved zone ends and raw snow-capped rock begins.

| Piece | Size (studs) | Use |
|---|---|---|
| `dwa-gate-portal` (LOD1) | 34 x 25 x 52 | grand gate: two pylons, stepped lintel, ajar stone doors, braziers, steps |
| `dwa-gate-recess` (LOD1) | 59 x 45 x 43 | funnel of cliff walls narrowing to the gate, stepped forecourt |
| `dwa-king-statue` (LOD1) | 23 x 27 x 40 | colossal seated king with axes; place two flanking the recess |
| `dwa-cliff-facade` (LOD1) | 58 x 33 x 56 | three carved tiers with parapets, slit windows lit amber, rock crown, snow cap |
| `dwa-terrace-ledge` | 45 x 23 x 18 | stepped ledge with merlons, end stairs, brazier |
| `dwa-rock-stair` | 18 x 37 x 14 | rune-riser staircase with landing |
| `dwa-chasm-bridge`, `dwa-chasm-bridge-broken` | 15 x 63 x 11 | rail-less stone bridge, intact and broken |
| `dwa-hall-column`, `dwa-hall-wall` | 10 x 10 x 36, 44 x 6 x 34 | pillar-hall interiors (use as modules inside carved rooms) |
| `dwa-forge-furnace` | 26 x 22 x 23 | working forge: furnace, lava channel, anvils, bellows, quench trough |
| `dwa-vent-face` | 21 x 14 x 37 | the only smoke source: vent cut into the rock face with soot and ember glow |
| `dwa-chain-lift` | 21 x 18 x 31 | winch frame with chain-hung platform |
| `dwa-rune-chest`, `dwa-weapon-rack`, `dwa-ore-crates` | props | containers for the interiors |

Assembly for IRONHEART FORGE (suggested): cliff-facade as the main mass, gate-recess in front, gate-portal at its apex, king-statue x2 flanking the recess, terrace-ledge and rock-stair joining the tiers, chasm-bridge across the approach gully (broken variant on the secondary route), vent-face on the flanks for smoke, hall-column/hall-wall/forge-furnace for the interior.

Still missing for a full set (listed by the owner's research, not built): switchback landing, gate-recess variants, arched hall wall corner pieces, chimney variants, great-hall furniture (long tables, throne, banners), armoury racks beyond the one rack, barracks and kitchen props.

## 10. Interior and lighting direction

### 10.1 Dwarves
- **One dominant light per room, the rest near black; light is the gameplay signal.** Forge amber (`#FF7A2A-#FFB04A`) = heat, crafting, danger. Rune cyan (`#5FD4E8`) = interactable or puzzle node. Torch/brazier flame = safe path. Gold only on high-value loot.
- Marker per room: `RoomLight` (`Kind` = Forge/Rune/Brazier/Shaft, `Range`, `Flicker`); the server does not care, the client builds Neon/PointLight from it. Emissive masks are the `_Neon` materials of the pieces (rune panels, forge mouth, lock gems, slit windows).
- Palette: dark stone `#2A2826-#4A4640`, bronze `#A87C3B`; the kit uses the existing Ironpeak palette (slate, slate dark, stone, brass) and adds the rune glow material.
- Rooms and loot containers:

| Room | Focal prop | Story prop | Containers |
|---|---|---|---|
| Pillar hall | column row with light shaft | fallen banner | none (route) |
| Great hall | stone throne | long tables, trophies | rune chest (rare) |
| Forge | furnace + lava channel | cold quench trough | ore crates, tool locker |
| Armoury | weapon rack wall | dented shield | weapon rack (T2), locker |
| Treasure vault | rune-sealed door | coin heaps | rune chest (T3), gold only here |
| Miners' barracks | bunks | half-played game | barrels, locker |
| Kitchen / storage | great cauldron | hanging meat | barrels, sacks |
| Mine shaft | timber scaffold, ladder | broken cart | ore crates |

### 10.2 Humans
- **Each room has one focal prop and one story prop; wear tells the story** (soot over the hearth, patched cloth, mismatched stools). Poor homes hold sacks and crates, rich homes chests and safes. Candle light `#FFB35A`; banners crimson `#8E2A2A`, blue `#2D4A8A`, gold `#D4A83A`; timber `#A98456/#6A4C30`, thatch `#B79A5C`, plaster `#D8CBB0` (existing Greenvale palette stays the source of truth).

| Room | Containers |
|---|---|
| Cottage | small chest, sack, crock |
| Farmhouse | crates, barrels, wardrobe, loft |
| Inn | barrel stack, cellar hatch (`hum-cellar-hatch`), lockbox |
| Blacksmith | ingot crate, weapon rack |
| Bakery | flour bin, hidden coin jar |
| Chapel / abbey | reliquary, bookshelf, donation box (HUM-01 uses `hum-ruin-chapel`) |
| Noble manor | ornate chest, safe |
| Great hall | treasury chest, trophy cabinet |
| Armoury | locked cage |
| Cellar | hidden cache (HUM-08) |
| Thieves' hideout | false-bottom crate |

Human interior props (chests, wardrobe, lockbox, reliquary, ...) are planned only; none is built yet. Dwarf props above are the first built set.

## 11. Cohesion and performance

- **One palette per realm.** The new pieces call the same `common.PALETTES` keys as the existing kits (`Greenvale | stone`, `Ironpeak | slate`, `Silverwood | bark silver`, `Ashlands | basalt`), so they share material names and colours; the only new materials are `Ironpeak | rune glow` and a few small named accents (ice, bone, brick, obsidian, mushroom cap, moon pool, charred wood).
- **Budgets.** Decor pieces 228-1,000 tris, landmarks at most 1,984 tris (LOD1 244-1,152, facade LOD1 396), far below the 2k/15k targets. At most 6 materials per piece (QA-enforced), single mesh per id, convex/box collision proxies in `<id>-collision.glb`, ground pivots, front -Y, every extent < 64 studs.
- **Not done: shared trim sheets.** The new pieces use flat palette materials only. Applying the realm trim sheets (Greenvale `gv_trim`, Ashlands trim, Ironpeak/mountain, per `docs/TRIM-SHEET-CONVENTION.md`) needs UV unwrapping per piece and is a planned follow-up; texel density is therefore not yet unified.
- **Lineups.** `tools/gen/surprise_lineup.py` renders existing kit pieces (left) next to the new pieces (right) per realm: `assets/previews/surprise-lineup/lineup-<realm>-{front,three-quarter}.png`. Findings: scale and level of detail are consistent for humans, elves and orcs; the dwarf set exposed a floating facade crown (fixed) and flat dark grey next to the Ironpeak kit's brass trim (brass trim bands added); existing Greenvale/Ashlands pieces render untextured in the lineup because their trim-sheet images are not appended, so only scale and silhouette are comparable there.

## 12. Batch 2 (2026-12-22): orc fortress and siege camp, dwarf hall, human interior props

| Id | Realm | Notes |
|---|---|---|
| `orc-spiked-tower` | orcs | landmark: 14 m tapering basalt tower, iron bands, radiating spikes, toothed spiked crown with brazier (944 tris) |
| `orc-iron-gate` | orcs | landmark: Isengard-style gate, two spiked towers, skull lintel, spiked iron bar gate (958 tris) |
| `orc-siege-ram`, `orc-catapult` | orcs | crude wheeled siege engines for camps and ambush sites (ORC-06) |
| `orc-prison-cage`, `orc-forge-pit`, `orc-scaffold-lift`, `orc-war-brazier` | orcs | camp set; war-brazier is the co-op extraction brazier (E3) |
| `dwa-switchback-landing`, `dwa-great-throne`, `dwa-hall-table`, `dwa-vault-hoard` | dwarves | stair landing, great-hall throne, feast table, treasure vault (gold only here) |
| `hum-ornate-chest`, `hum-wardrobe`, `hum-reliquary` | humans | noble chest, farmhouse wardrobe, chapel reliquary |

Dwarf gate portal, recess funnel, king statue, rock stairs, chasm bridge, forge unit and vault door from the research notes were already built in the previous round (section 9). Still open: dwarf arched hall corner pieces, human cottage/inn props, elf interior props, orc armoury and longhouse props.


## 13. Batch 3 (2026-12-22): trim sheets, lean-and-spike pass, interior props, king-statue LOD1

**Trim sheets (all 90 pieces).** The flat palette materials are replaced by one shared realm sheet per piece, with UVs and a vertex-colour AO/wear layer (`Col`), by `tools/gen/surprises_trim.py` (read-only reuse of `gv_trim` face cutting, UV layout and AO). Nothing new was generated; the sheets are reused:

| Realm | Exterior sheet (16 studs per cell, 15 px/stud) | Interior sheet (8 studs per cell, 30 px/stud) |
|---|---|---|
| Humans | `greenvale-trim` (same sheet as the Greenvale landmarks) | `crownguard-interior-trim` |
| Elves | `silverwood-trim` | `silverwood-interior-trim` |
| Dwarves | `ironpeak-trim` | `ironpeak-interior-trim` |
| Orcs | `blacktusk-trim` (Ashlands basalt/ash/ember/bone/cloth cells plus plank, hide, rope, bark) | `blacktusk-interior-trim` |

The Silverwood, Ironpeak, Blacktusk and Crownguard sheets come from the unmerged branch `claude/realm-trim-sheets` (commit 9a627f2, cherry-picked unchanged as d3e4ee4). The mountain sheet (`loving-mclaren`) was not used: the Ironpeak sheet has rune plate, gold band and ashlar cells that fit the dwarf pieces better. Props, containers and furniture use the interior sheet (`surprises_trim.INTERIOR_NAMES`); landmarks and sites use the exterior sheet.

- Cell choice per material: explicit alias, else nearest cell colour in CIE Lab. The mapping is written into every spec (`textures.cellMap`).
- Glow (`_Neon`) faces stay flat in a sibling mesh `<object> | glow1`, so every mesh keeps one material (same idea as the Greenvale stone-sheet split). Emissive mask is still a later step.
- Cost: each GLB embeds its sheet maps (about 5-6 MB). For the upload the three maps per sheet should be uploaded once and applied as `SurfaceAppearance` by script, not once per mesh.
- Limits: textures and UVs are only checked in Blender renders; no Studio import. Gold on Greenvale pieces maps to the iron cell (the sheet has no brass cell).

**Lean-and-spike pass.** `orc-spiked-tower` and `orc-iron-gate` rebuilt asymmetric per LORE-RULEBOOK (crude, crooked, spiked): the tower stack leans further with each section, crooked bands, timber props, 20 uneven spikes, a broken toothed crown with a fallen tooth, askew door, torn banner; the gate has one tall leaning tower and one broken tower, a sagging lintel, an arch ring that does not close, bent and missing bars, crooked cross bars and spiked palisade stubs. They are still lighter and boxier than the organic Ashlands war gate; more organic shaping needs sculpted geometry.

**King statue LOD1.** `dwa-king-statue` LOD1 is now a 172-triangle box proxy (LOD0 1,400).

**Interior props and loot containers (19 pieces, each with snap points).** Snap points and loot metadata are in each spec (`snapPoints`: name, kind, `posStuds`, `yawDeg`; kinds wall / floor / corner / light / prop-slot / loot-spawn) and as custom properties on the root (`eldoria_snap_points`, `eldoria_loot_container`).

| Realm | Pieces |
|---|---|
| Humans | `hum-cottage-hearth`, `hum-inn-bar`, `hum-smithy-anvil`, `hum-cottage-bed`; loot containers `hum-barrel`, `hum-crate-stack` |
| Elves | `elf-root-table`, `elf-talan-bed`; loot containers `elf-carved-chest`, `elf-leaf-shelf` (rack) |
| Dwarves | `dwa-hall-corner`, `dwa-bunk`, `dwa-kitchen-hearth`; loot containers `dwa-barrel`, `dwa-tool-locker` |
| Orcs | `orc-war-table`; loot containers `orc-armoury-rack`, `orc-loot-chest`, `orc-barrel` |

Loot-container variants in the catalogue now: chest (hum ornate, elf carved, orc hide-bound, dwa rune), barrel (hum, dwa, orc), crate (hum, dwa ore crates), rack (elf leaf shelf, orc armoury, dwa weapon rack), locker (dwa tool locker). Tier and default table in each spec are suggestions; the server owns the actual loot.

Still open: more interior kit pieces (human chapel and manor furniture, elf talan walls, orc longhouse walls), emissive masks, UV/texel-density review in Studio, an orc tower/gate sculpt pass.


## 14. Collision spec (2026-12-22)

Every `env-surprise-*` spec now carries a `collisionSpec` and every piece has `assets/export/<id>-collision.glb` (separate low-poly Box/Hull meshes named `COL ...`). Realm sessions: put the proxies on a hidden anchored model next to the visual MeshPart, `CanCollide = true`, `CollisionFidelity = Box` (Hull for the ramps), and set `CanCollide = false` on the visual mesh and on the sibling `| glow` meshes.

- `proxies`: name, fidelity, `centerStuds`, `sizeStuds` (same frame and pivot as the visual mesh).
- `passable`: clearance volumes that must stay open (gate portal passage, gate recess funnel lane, iron-gate lane, hall-wall bays, root portal, moon arch, chapel door and aisle). The build fails if a proxy intersects one.
- `nonCollidable`: banners and cloth, flames and glow, spike tips, ropes and chains, small clutter under about 0.5 m, plus piece-specific entries (ajar door leaves, iron bars of the gate lane, rune dashes).
- Stairs are Hull ramps (rock stair, both switchback flights); steps are 0.17-0.22 m, bridges and landings are walkable boxes.
- `surfaceCoverage`: share of visible solid surface within 0.35 m of a proxy. Where it was under 0.7, missing solid was voxelised (0.5 m cells, at least 0.2 m2 of surface, never inside a clearance) and added as up to 12 `auto` boxes (`autoProxies`). Median coverage 0.91. Lowest: orc obsidian ring 0.29 (thin obsidian spikes, deliberately not solid beyond the base) and giant ribcage 0.58 (ribs passable on purpose).
- Checked by `mise run assets prepare <id>` / `validate <id>` (`tools/collision-spec.mjs`) and `mise run test:assets` (`tests/surprise-collision.test.mjs`, 98 tests). Not yet verified in Studio; the proxies are axis-aligned boxes, so leaning parts (orc tower and gate) are approximated.


## 15. Proposal: upload trim sheets once, apply SurfaceAppearance by script (not executed)

Measured 2026-12-22: the 90 uploaded GLBs total 522.6 MB (max 6.1 MB); a typical piece carries about 5.5 MB of embedded maps (albedo 2.9 MB, normal 1.35 MB, roughness 1.27 MB) and only about 30 KB of geometry. There are 8 distinct sheets (4 realms x exterior/interior), so uploading each sheet's 3 maps once is about 24 Image assets and about 44 MB, a saving of roughly 90 % (about 480 MB) plus 90 duplicated image uploads avoided.

Plan: (1) the export step writes geometry-only GLBs (materials by name, no images, e.g. `ironpeak-trim`); (2) one sheet-upload step per sheet (Image assets, owner's yes needed); (3) a small script (shared with the realm sessions) maps material name to a `SurfaceAppearance` with the 3 image ids after import; the sheet to image-id table lives in `assets/catalog`. Risks: the importer must keep material names (verify on one piece in the test place first); changing already uploaded pieces means a new upload of 90 light files (Open Cloud cannot delete the old ones). Nothing is uploaded or changed by this proposal.
