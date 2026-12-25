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

## Current slice: ambient animals (implemented, not yet verified in Studio)

Deer, roe deer and rabbit live around players in sandbox and realm places (never the hub): folder
`workspace.Wildlife`, states idle / graze / walk / alert / flee, no loot, no damage. The wolf stays the hostile enemy
and only takes its new model (`Creatures.Wolf_Default`). Code: `Wildlife.server`, `WildlifeBrain`, `WildlifeRules`,
`WildlifeLibrary`, `EldoriaWildlifeAnim`, shared `WildlifeClips` and the generated `WildlifeManifest`. A species with
`assetId = 0` or a failed load is left out.

Interim deviations from the plan above:

- A standalone spawner instead of the passive faction of `Mobs.luau`, because Mobs is tied to damage and loot.
- Movement by `Humanoid:MoveTo` (server-owned); not benchmarked.
- Caps: 6 animals per player, 24 in total; ring 80-200 studs, despawn beyond 300 (placeholder numbers).
- Animals are undamageable and block no arrows, blades or sight (`CanQuery` and `CanCollide` off).

Migration with the hunting slice: move the species onto the shared creature path (`WildlifeDefs`, passive faction in
the adapter, carcass attributes), make the models queryable, replace the health reset by real damage and server-owned
drops, then delete `Wildlife.server`. `WildlifeBrain` stays or merges into the Mobs passive behaviour; decide then.

## Open questions

- Should predators other than the hostile wolf exist as neutral (retaliating) animals? (Proposal: only Ash Hog.)
- Fishing and taming are out of scope for this concept.
- Do carcasses persist for others (loot competition) or belong to the killer for a short time? (Proposal: killer only for 10 s.)
- Robux angle: none for wildlife; any later product must follow ADR-0018.
