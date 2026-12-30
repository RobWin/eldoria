# Wildlife design (concept and data plan, DRAFT)

Status: concept only. Nothing here is implemented, modelled or tested in Studio. All numbers are balancing
hypotheses. Eldoria is an extraction, action and fun game, not a survival simulation: wildlife exists for
world life, quick risk/reward moments and crafting material, not for hunger management.

## Principles (learned from Minecraft, WoW, Valheim, Monster Hunter, RDR2; nothing copied)

- Few states, readable at a glance: Idle, Wander, Flee. Only a few species ever fight back.
- Short interactions: hold 1-2 s to skin or carve; optional second carve for a bonus roll (Monster Hunter idea).
- Drops are a handful of categories, not dozens of items, so crafting stays readable.
- Food is a short combat buff or heal. No hunger bar, no spoilage.
- Extraction link: carcass loot is carried out like any other loot and is at risk until extracted.
- Rare animals are chase targets with a guaranteed high-tier material (golden boar, white stag).
- Cheap to run: many animals must cost far less than enemies (see Technical plan).

## Species plan (starter set, 2-3 common per biome plus 1 rare)

| Biome | Common | Rare variant | Notes |
|---|---|---|---|
| Greenvale (human lands) | Deer, Rabbit, Pheasant | Golden Boar (flees fast) | Wolves and boars stay hostile enemies |
| Silverwood (elves) | Moonhare, Songbird, Elk | White Stag | Stag drops Elderwood-grade antler |
| Ironpeak (dwarves) | Mountain Goat, Cave Bat flock, Rock Lizard | Crystal Goat | Goat hide for dwarf gear |
| Ashlands (orcs) | Ash Hog (neutral: retaliates), Cinder Lizard | Ember Hog | Ash Hog = the only retaliating one |
| Shadowmarsh | Marsh Frog, Heron | Ghost Heron | Event-adjacent |

Sizes: small (rabbit, bird: 1 hit, no skin step), medium (deer, goat: skin), large (elk, hog: skin plus carve).

## Behaviour (reuse the existing engine FSM)

`src/shared/SurvivorCore/systems/Mobs.luau` already has Faction hostile / passive / neutral: passive = wander plus
flee from a player within aggroRange or after damage (`fleeUntil`); neutral = flees or retaliates only when struck.
Eldoria currently hard-codes `Faction="hostile"` in `SurvivorCoreAdapter.mobAttributes` (line ~304).

Gaps to close: a passive Faction path in the adapter, a leash clamp for the flee target (none today), a spawn
table and density cap, and animals that despawn far from players.

## Drops and categories

| Category | Items (proposal) | Used for |
|---|---|---|
| Meat | RawMeat (small), RawGameMeat (medium/large) | Cooking: short heal/buff |
| Hide | RabbitPelt, DeerHide, ThickHide, RareHide | Armour, repair kits (ADR: wear and repair, see ITEM-SYSTEM.md) |
| Bone | SmallBone, HornAntler | Tool and weapon crafting, repair |
| Feather | Feather, FineFeather | Arrows, cosmetics |
| Sinew/Fat | Sinew, Fat | Bowstrings, bindings, torches |
| Essence (rare animals only) | HuntEssence | Recharges enchant gems (ties into charged enchantments) |

Existing materials to reuse: WolfPelt, BoarHide, BoneShard, RatTail; Bread, Wildberries and HealingSalve stay as
they are. New item defs follow `docs/ITEM-SYSTEM.md` (rarity tiers; animals roll a tier for the material: common
animals mostly Common, rare animals Uncommon and above; Legendary material only from event animals).

## Cooking (simple)

- Campfire or cooking station (the catalogue has ENV-031 "Campfire cooking station", no gameplay yet).
- RawMeat to CookedMeat in 1-2 s; CookedMeat: heal over time or +damage/+stamina buff for 60-120 s.
- Rarer meat gives a stronger or longer buff. No hunger bar.
- A tutorial animal next to the spawn teaches hunt, skin, cook.

## Extraction, risk and fun hooks

- Carcass loot enters the inventory only when the hold-to-skin completes; interruption by damage cancels it.
- Fleeing herds near enemy camps may optionally alert nearby enemies (off by default, needs playtest).
- Rare animals appear in contested zones, giving a reason to enter danger.
- Skinning costs 1 durability on the knife/tool (links to wear and repair); better knives carve faster or add a bonus roll.

## Technical plan (Roblox)

- Animals are not Humanoid-heavy: prefer the creature rig contract (Quad/Biped, `RigKind`, parts rig) with server-light
  wander and client-side gait animation (`CreaturePose`). Humanoid only if the existing Mobs path requires it; benchmark
  before scaling beyond a few dozen animals (forum evidence is anecdotal, no official numbers).
- Per-player density cap about 8-12 animals, species caps per biome, despawn beyond about 200-300 studs, respawn 60-120 s
  after the player leaves.
- Server owns drops, tiers and loot rolls; clients only play animation (AGENTS.md authority rules). Carcass skinning goes
  through the existing Mobs carcass pipeline (`CarcassItem`, `CarcassYield*`, `CarcassSeconds`), currently inactive.
- Loot today is granted on the legacy `Humanoid.Died` path in `EldoriaServer.server.luau` (~576-592); carcass-based loot
  needs a decision whether to unify the two paths.

## Models (Blender, like Goblin and Wolf)

One generator per animal family, rigid-part rigs reusing the Quad joint list (deer, elk, hog, goat, rabbit-sized
variants), a small Bird/Flock family (simple wing-flap, may stay Body-style), cheap lizard/frog family. Each rare variant is
a recolour plus small accessory (antlers, glow) of the common model. Uploads only after explicit approval per package.

## Data plan (additions, in order)

1. Item defs: ~12 animal materials plus RawMeat/CookedMeat variants (ItemData or the new ItemRules-based tiers).
2. `WildlifeDefs` table (server): species id, faction (passive/neutral), HP, speed, flee/aggro radii, biome, rarity
   weight, carcass yield table, skin time, size class, template name. Data-driven, validated by a test.
3. Spawn table per zone with density caps; rare-variant chance 1-3 %.
4. Recipes: CookedMeat, repair kits (Hide + Bone), bowstring (Sinew), gem recharge (HuntEssence, with Elemental gems).
5. Adapter/Port: passive faction path, leash clamp, carcass attributes (needs plan check and tests).
6. Models, rigs, then Studio import and playtest.

## Current slice: ambient, showcase and farm animals (implemented; spawning and textures seen in a local Studio play test, hub and realm places not yet verified)

Twelve species: deer, roe deer, rabbit, wolf, pig, sheep, goat, cow, horse (rig `Quad`, 12 parts; the wolf has a 13th, the
movable lower `Jaw`) and hen, rooster, goose (rig `Bird`, 10 parts). The export source is the faceted toy mesh of each
species. Since 2026-12-29 the uploaded assets of the eleven species other than the wolf hold it too (version 2 of each id; the
earlier fur and feather meshes are version 1, see the release order below); the wolf has its own toy mesh under its own id
(next paragraph). All live in `workspace.Wildlife`, are server-owned, cannot be
damaged and give no loot. What a place gets depends on its role (`WildlifeRules.MODES`):

The wolf's toy-style mesh has flat colour textures and was uploaded 2026-12-27 as 114032406348678 (no published place uses it
yet; no playtest with a spawned enemy). It has 13 parts: `Jaw` (motor `Jaw`, parent `Head`, hinge at the mouth corner, negative X
opens) with tongue, mouth interior and teeth. The pounce gapes it (about 30 degrees) in the spring and snaps
it shut at the contact time, the death pose holds it about 10 degrees open and the run pants a few degrees; all other
clips leave it closed; the superseded 133244102577103 has no `Jaw` part.

| Role | Animals |
|---|---|
| hub | Showcase only: one tame animal of each species on a ring (about 44-68 studs) around the first SpawnLocation |
| sandbox | The same showcase plus the ambient deer, roe deer and rabbits around players |
| realm | Ambient deer, roe deer and rabbits; tame farm animals near the villages of the realm's map data |

- Ambient animals: states idle / graze / rest / walk / alert / flee (the replicated attribute `WildlifeState`). Idle lasts
  2-5 s; a graze lasts at least as long as the species' longest graze clip (deer 9 s) and a rest longer than its longest
  rest clip (deer: one 14 s lie, then standing clips; per-species numbers in `WildlifeBrain.SPECIES/TAME`, checked against
  `WildlifeClips` by a test). A threat or alarm ends graze and rest at once (alert, then flee) for wild animals; tame
  animals ignore both (but see the startle run below). Birds never rest (idle / graze = peck / flap / walk).
- Variety (client only, presentation): `EldoriaWildlifeAnim` picks a clip with `WildlifeClips.Pick` on every state change and
  again whenever a clip has played to its end, from a client-local random generator: idle plays the base clip or a short
  variation (deer shake; wolf lookaround/shake; tail swish, head shake for the farm animals), graze plays the graze clip,
  rest plays ONE lying clip first (deer lie, rabbit loaf, quadruped rest; the horse dozes standing) and standing clips
  after it (deer lookback and drink, rabbit sit and groom, the idle variations).
- Clips are authored in `tools/gen/creatures` (`wildlife_motion.py`, `quad_motion.py` for wolf, pig, sheep, goat, cow and
  horse, `bird_motion.py`), ported to `WildlifeClips.luau` and compared by generated parity rows. The motions are modelled
  on general knowledge of the animals (documented per species in `quad_motion.py` and `bird_motion.py`); no footage was analysed. The ground
  offsets of the manifest hold 64 samples per clip; the export fails if a standing clip lets the head instead of a foot be
  the lowest point, a lying clip lets head or tail be, or the interpolated offsets sink the body into the ground.
- Tame animals keep a fixed home, wander 6 studs (showcase) or 9 studs (farm) and never flee: no alert or flee state, the
  home never moves. Farm species only make a short startle run inside that circle (next section). The showcase wolf is tame
  and cannot be hit; in realms the wolf stays the hostile enemy and only takes its model (`Creatures.Wolf_Default`).
- The hostile wolf uses the wolf `run`, `pounce` and `death` clips of `WildlifeClips` through `EldoriaCreatureAnim`
  (choice and timing in `EnemyWolfClip`, see docs/CREATURE-DESIGN.md). Unit and source-text tests only; not verified in
  Studio.
- Showcase animals stand on any solid floor (`FloorProbe`: roofs, walls, steps and water are respected).
- Farm groups are read at run time from the `village_*` points of `NavRealmData` (today only the entry `four` has any),
  stand on natural open ground, appear while a player is within 300 studs, leave beyond 340 and have their own cap of 24.
  A group without a suitable place is left out.
- Showcase and farm animals count neither for the ambient caps nor for the ambient despawn.

Code: `Wildlife.server`, `WildlifeBrain`, `WildlifeRules`, `WildlifeTame`, `FloorProbe`, `WildlifeLibrary`,
`EldoriaWildlifeAnim`, shared `WildlifeClips` (sources `wildlife_motion.py`, `sample_quad`, `bird_motion.py`) and the
generated `WildlifeManifest`. A species with `assetId = 0` (not uploaded yet) is left out silently, a failed load with a
warning.

`export_wildlife.py` writes the upload GLBs from the blend named by `source` in `assets/specs/creatures-<species>-v1.json`:
`assets/source/eldoria-creatures-<species>-toy-v1.blend`, except for the wolf, whose source is
`assets/source/eldoria-creatures-wolf-v1.blend` (`tools/gen/creatures/wolf.py`). Each GLB has one material and three embedded
palette maps (colour, normal, roughness). The part centres and ground offsets of the manifest belong to these toy meshes, and
the asset ids hold the matching uploads (assets/catalog/roblox-asset-ids.md). With a manifest and an asset from different
meshes `WildlifeLibrary` rejects the layout (the animal is missing) or places the parts slightly off.

The wolf's asset 114032406348678 (2026-12-27) was exported before the palette export existed, from
`assets/source/creatures-wolf-v1-fur.blend` with its own baked colour, normal and roughness maps. The current exporter writes
the same parts from the flat source but with palette maps and other UVs, so it **does not reproduce the uploaded GLB byte for
byte** (its SHA-256 differs from the table). The next wolf upload will have the palette look.

Release order for the eleven other species (agreed 2026-12-29), done except the place sync: the goose was uploaded first as a
canary (revision 2) and fit the new manifest in Studio. PR 572 was merged (530401ce), then the other GLBs were uploaded over
their existing ids (these eleven are now version 2, moderation Approved). Checked: all built from main code in a throwaway
local Studio place and animate; lie/rest poses seen for deer, roe deer and goat. Still open: no real place (hub, Vier Reiche)
is synced yet; until a place runs the new manifest, a species whose asset and manifest differ is missing or slightly misplaced
there. Rollback of these eleven needs both asset version 1 of the ids and their `WildlifeManifest.luau` entries from before
commit c996a68e.

PR 572 also uploaded a second toy wolf as version 2 of 133244102577103. The owner chose the wolf described above, so that
second wolf and its sources are removed and the id is superseded. Rollback of the wolf is separate: it needs its entry in
`WildlifeManifest.luau` from before commit c996a68e, asset version 1 of 133244102577103 and the 12-part wolf spec of that time.

### Startle run of the farm animals (implemented; unit tests and Blender poses only, not seen in Studio)

Tame pig, sheep, goat, cow, horse, hen, rooster and goose (showcase and farms) run a few strides when a player sprints past.
Tame deer, roe deer, rabbit and wolf do not. It is its own `WildlifeState` `startle`, separate from the flight of wild animals.

- Trigger: a living player within 12 studs whose horizontal speed is at least 1.2 times the base speed of the race
  (`MovementClips.SPRINT_ENTER` and `baseSpeed`, measured by the server from the character's velocity). Walking and jogging
  never trigger. The result is presentation only, so a faked speed gains nothing.
- Route (`WildlifeBrain`): straight legs between points of the wander circle, preferring goals away from the nearest player and
  without turning back. Every leg holds at least one stride before the animal arrives (2.5 studs from its goal) and keeps
  a species distance (`clear`, half the `Blocker` plus half a player) to every player, or the present distance if a
  player is already closer. Players are taken where they stand when a leg is chosen; one who runs into a leg afterwards
  is not avoided.
- End: at the first arrival after 2 s, after 6 s at the latest, when the animal is stuck, or when no further leg exists. Then idle,
  15 s without a new run, and the usual calm states. Without any valid way at the start the animal stays calm and tries again
  after 1 s at the earliest.

| Species | Run speed (studs/s) | Stride (studs / s) | Footfall |
|---|---|---|---|
| Pig | 7.8 | 2.8 / 0.36 | transverse gallop, quick and low |
| Sheep | 7.4 | 2.8 / 0.38 | half-bound |
| Goat | 7.9 | 3.0 / 0.38 | springy half-bound, two airborne phases |
| Cow | 6.4 | 3.2 / 0.50 | heavy transverse gallop |
| Horse | 7.4 | 3.4 / 0.46 | transverse gallop, one gathered suspension |
| Hen | 5.0 | 1.6 / 0.32 | alternating steps, briefly airborne |
| Rooster | 5.6 | 1.9 / 0.34 | alternating steps, briefly airborne |
| Goose | 6.1 | 2.2 / 0.36 | waddling run, one wing beat per step |

The speed equals travel / duration of the `run` clip, so the client plays it at about its natural rate (its limit is 2). The
strides are much shorter than a real gallop, because one has to fit into 3.5 studs (radius 6 minus the arrival distance,
from the middle of the circle). The footfall orders are the textbook orders of these gaits, written from general knowledge;
no video was available or analysed, and the timing and which species gets which gait are modelling choices.
`check_wildlife_motion.py` checks that planted feet move with the ground and that the lift only occurs with no foot down. All
speeds, radii and times are balancing placeholders.

Interim deviations from the plan above:

- A standalone spawner instead of the passive faction of `Mobs.luau`, because Mobs is tied to damage and loot.
- Movement by `Humanoid:MoveTo` (server-owned); not benchmarked.
- Ambient caps: 6 animals per player, 24 in total; ring 80-200 studs, despawn beyond 300 (placeholder numbers).
- Animals are undamageable and block no arrows, blades or sight (their body parts have `CanQuery` and `CanCollide` off).
- Large species (deer, roe deer, pig, sheep, goat, cow, horse) are solid for player characters only: an invisible,
  massless `Blocker` part welded to the root, in collision group `AmbientBlocker`, which collides with `Players` alone.
  World parts, enemies, other animals and `Default`-group raycasts pass through. Rabbit, hen, rooster, goose and the
  tame wolf stay walk-through. Sizes: `BLOCKERS` in `WildlifeLibrary`. Behaviour in Studio is UNVERIFIED.

Migration with the hunting slice: move the species onto the shared creature path (`WildlifeDefs`, passive faction in
the adapter, carcass attributes), make the models queryable, replace the health reset by real damage and server-owned
drops, then delete `Wildlife.server`. `WildlifeBrain` stays or merges into the Mobs passive behaviour; decide then.

## Open questions

- Should predators other than the hostile wolf exist as neutral (retaliating) animals? (Proposal: only Ash Hog.)
- Fishing and taming are out of scope for this concept.
- Do carcasses persist for others (loot competition) or belong to the killer for a short time? (Proposal: killer only for 10 s.)
- Robux angle: none for wildlife; any later product must follow ADR-0018.
