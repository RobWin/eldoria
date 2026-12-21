# Item registry (slice 2a)

Status: schema, validator and first public content exist with Lune tests; **nothing is wired**. Legacy
`src/shared/Eldoria/ItemData.luau` stays the runtime catalog and is unchanged.

- Module: `src/shared/Eldoria/ItemRegistry.luau` (pure Luau: no requires, no Instances, no services, no file access).
  The generic core `src/shared/Eldoria/DefinitionRegistry.luau` (see `docs/DEFINITION-REGISTRY.md`) is injected.
- Content: `src/shared/Eldoria/content/ItemsWeapons.luau`, `ItemsArmor.luau`, `ItemsGems.luau`, `ItemsPotions.luau`
  (plain definition arrays, no requires). Rojo maps `src/shared/Eldoria` by `$path`, so `content/` needs no project
  change.
- Tests: `tests/shared/ItemRegistryCases.luau`, registered in `tests/run.luau`.

## Dependency and sequencing

Branch `feat/item-registry` is based on `feat/definition-registry` (dd9c55e), which is not on `main` yet. The owner
decision on the standalone core (see `docs/DEFINITION-REGISTRY.md`, "Reuse decision") is still open. A PR for this
slice goes **after** the definition-registry PR. `src/server/ItemRules.luau` (PR #67) does not exist on this base;
nothing here reads it.

## API

```luau
ItemRegistry.spec()                                   -- fresh DefinitionRegistry spec, name "items", schemaVersion 1
ItemRegistry.validateFamilies(DefinitionRegistry, registry) -- { ok, problems }
ItemRegistry.build(DefinitionRegistry, lists, options?)     -- (registry?, problems)
--   lists   = { ItemsWeapons, ItemsArmor, ... }          arrays of definitions, concatenated in order
--   options.reservedIds       = set of ids that must not be used (tests pass ItemData.Items)
--   options.knownModelSpecIds = set of asset spec ids; when absent the check is skipped
ItemRegistry.FAMILIES, ItemRegistry.RARITIES, ItemRegistry.ID_PATTERN, ItemRegistry.MODEL_SPEC_PATTERN
```

`build` concatenates the lists, creates and loads the registry, and stops with the load problems if the atomic load
fails. Otherwise it runs `validateFamilies` and the option checks and returns the registry only when there is no
problem at all. Nothing throws for bad content.

`validateFamilies` returns `unknown-registry` for a nil/non-table argument (before touching it), passes through the
core's `registry-not-loaded` / `unknown-registry` from `DefinitionRegistry.validateAll`, and returns `unknown-registry`
for a loaded registry that is not named `items`, whose `all` is missing or fails, or whose definitions do not carry the
items shape (a foreign schema registered under the name `items`). It never throws. An unloaded registry never validates
vacuously.

## Schema (schemaVersion 1)

| field | type | rule |
| --- | --- | --- |
| `id` | string | PascalCase `^[A-Z][A-Za-z0-9]*$` (same as legacy), unique, not a reserved legacy id |
| `displayName`, `description` | string | required |
| `family` | enum | `Weapon`, `Armor`, `Material`, `Gem`, `Potion` |
| `rarity` | enum | `Common`, `Uncommon`, `Rare`, `Epic`, `Legendary` (names as in ItemRules) |
| `baseValue` | integer | `>= 0`; the pre-rarity base value `B` of ItemRules (see "Rarity is applied at runtime") |
| `tradeable` | boolean | required |
| `maxStack` | integer | 1..9999; `Weapon` and `Armor` must be 1 |
| `footprint` | table | `width` 1..4, `height` 1..4 (integers), `canRotate` boolean |
| `visual` | table | `modelSpecId`: `"Pending"` or an asset spec id like `GEAR-001` (`^[A-Z]+%-%d%d%d$`) |
| `weapon` | table | Weapon only: `weaponType` sword/axe/mace/dagger/staff/bow, `damage` integer >= 1, `speed` number >= 0.1 |
| `armor` | table | Armor only: `slot` helmet/chest/gloves/boots, `defense` integer >= 0 |
| `gem` | table | Gem only: `element` Fire/Frost/Storm/Venom/Holy/Shadow, `charges` integer >= 1 |
| `potion` | table | Potion only: `effect` Heal/Stamina, `magnitude` integer >= 1 |

Helmets, gloves and boots are family `Armor` with `armor.slot`. `Material` carries no sub-table and has no content
file in this slice. The footprint field names (`width`, `height`, `canRotate`) and `maxStack` deliberately match the
names GridInventory reads from legacy definitions. There is no `tags` field and no `dropWeight` field: an undeclared
key such as `dropWeight` fails `load` with `unknown-field`.

### Rarity is applied at runtime (no double scaling)

ItemRules (`src/server/ItemRules.luau`, PR #67) scales an item by the rarity of the **instance**: stat multiplier
1.0/1.15/1.35/1.6/2.0 and value multiplier 1/2/5/12/30 for Common..Legendary. ItemRules is **not wired** and does not
exist on this base branch. Instance rarity is authoritative; `def.rarity` is only the default rarity of a new instance
(see `docs/ITEM-SYSTEM.md`, which arrives with the ItemRules commit cffa68f and is not on this base either).

- Scaled fields are only `baseValue`, `weapon.damage` and `armor.defense` (ItemRules `scaledStat(base, rarity)` takes a
  rarity; `value(baseValue, condition)` takes a Condition). They are **pre-rarity** bases: they depend on the item type and craft tier, never additionally on
  `def.rarity`. Within a family they stay in one band (test: baseValue max/min <= 3, weapon damage max/min <= 2, armor
  defense max/min <= 3); scaled bases are >= 5 because smaller ones collide after rounding.
- `gem.charges` and `potion.magnitude` are **absolute** values (ItemRules `recharge` takes raw charges); rarity does not
  scale them.
- Valuation of stackables (Gem, Potion, Material) is **open**: whether `baseValue` is per unit and how rarity applies to
  a stack is not decided.

Example (gear only, full Condition): `HuntersLongsword` damage 14, baseValue 40.

| instance rarity | damage (x stat) | value (x value) |
| --- | --- | --- |
| Common | 14 (x1.0) | 40 (x1) |
| Legendary | 28 (x2.0) | 1200 (x30) |

Current bases (damage/speed/baseValue; defense/baseValue; charges/baseValue; magnitude/baseValue):

| family | items |
| --- | --- |
| Weapon | HuntersLongsword 14/1.0/40, ThornwoodDagger 9/1.6/30, IronboundMace 18/0.8/45, AshgroveShortbow 13/1.1/45, StormcallerStaff 16/0.9/50 |
| Armor | QuiltedGambeson 10/40, EmberforgedCuirass 14/60, RivetedHelm 7/30, WayfarerBoots 6/25, LeatherGrips 5/20 |
| Gem | CinderShard 3/15, RimeStone 5/25, DuskGarnet 8/35, DawnTear 12/45 |
| Potion | MinorMendingDraught 25/15, SteadfastBrew 20/12, TrailRunnerTonic 35/20, GreaterMendingDraught 60/30 |

### Problem codes added by this module

| code | raised by | meaning |
| --- | --- | --- |
| `missing-family-data` | validateFamilies | the family's own sub-table is absent (e.g. Weapon without `weapon`) |
| `unexpected-family-data` | validateFamilies | a foreign sub-table is present (e.g. Armor with `weapon`) |
| `gear-stackable` | validateFamilies | Weapon/Armor with `maxStack` other than 1 |
| `bad-model-spec-id` | validateFamilies | modelSpecId is neither `"Pending"` nor `^[A-Z]+%-%d%d%d$` (e.g. `pending`, `GEAR 001`) |
| `reserved-id` | build (needs options) | id is in `options.reservedIds` |
| `unknown-model-spec-id` | build (needs options) | well-formed modelSpecId missing from `options.knownModelSpecIds` (e.g. `GEAR-999`) |
| `wrong-type` | build | `lists` / `options` malformed; `lists` and each list must be plain arrays (keys exactly 1..n: no keyed tables, no holes), so no definition is silently dropped |

All core codes (`duplicate-id`, `bad-id`, `missing-required`, `unknown-field`, `wrong-type`, `out-of-range`,
`unknown-enum-value`, ...) come from `DefinitionRegistry` unchanged.

### Model spec ids

The test collects every `id` at any depth of `assets/specs/*.json` (through the `guardIo` helper in `tests/run.luau`)
and passes it as `knownModelSpecIds`. A matching modelSpecId proves **only** that a spec entry exists. `GEAR-001`
(`HuntersLongsword`) is the "Human longsword" entry in `assets/specs/environment-library-v2.json`; that kit is a
candidate: not imported, not uploaded, no Roblox asset. All other items use `"Pending"` (no Blender model yet).

## Adding an item

Add one definition table to the matching content file. Nothing else changes: no code, no registration. Run
`lune run tests/run.luau`; the item-registry suite builds all content with the legacy ids reserved and the asset spec
ids known.

```luau
{
	id = "RimeStone",
	displayName = "Rimestone",
	description = "A pale blue stone that frosts the fingers of anyone who holds it too long.",
	family = "Gem",
	rarity = "Rare",
	baseValue = 25,
	tradeable = true,
	maxStack = 20,
	footprint = { width = 1, height = 1, canRotate = false },
	visual = { modelSpecId = "Pending" },
	gem = { element = "Frost", charges = 5 },
},
```

## Content organisation

Public definitions live in `src/shared/Eldoria/content/Items*.luau`, one file per family group. They replicate to
clients, so they contain **no** loot weights, drop odds or other private rule data (a test scans the content sources
for `dropWeight` and `weight =`). Private loot data will live later only in `src/server/content/`, which this slice
does not create. Rarity-to-drop-weight stays in server ItemRules.

First content: 18 items (5 weapons, 5 armor, 4 gems, 4 potions); rarities Common 7, Uncommon 4, Rare 3, Epic 2,
Legendary 2. All ids are original and distinct from the 29 legacy ItemData ids.

## Relation to legacy ItemData

Additive. ItemData (29 items: Material/Tool/Consumable) remains the runtime catalog used by the client, server, the
SurvivorCore port (via the adapter) and GridInventory. A derived compatibility view from the registry into the shape
those consumers read is a later slice, gated on the UI/inventory session that owns GridInventory, placement defaults
and the port call sites. Until then the legacy ids are reserved in tests so the two sets cannot collide.

## Loot-table shape (proposal only, not code)

To be agreed with the UI/inventory session before any coding:

```luau
-- server-only, src/server/content/LootTables.luau (not created)
{ tableId = "ForestChest", entries = { { itemId = "CinderShard", weight = 40, min = 1, max = 3 }, ... } }
```

- Server-only; never replicated.
- `itemId` is a `ref` with `idRef = "items"`, validated by `DefinitionRegistry.validateAll({ items, lootTables })`.
- `weight` integer > 0, `min`/`max` integers with `1 <= min <= max <= maxStack` of the item (a cross-field check).

## Not done in this slice

- Not wired into any server or client script, the SurvivorCore port, the adapter, GridInventory or InventorySchema.
- No loot-table code, no ItemData merge or derived view, no ItemRules wiring, no `Instance.gear`.
- No Blender models or generators, no uploads, no Studio run.
- Verified only by Lune unit tests and static checks.
