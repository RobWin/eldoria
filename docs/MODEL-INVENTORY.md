# Asset and model inventory

For the current list of 3D models (specs, uploaded ids, planned ones) see [MODEL-CATALOG.md](MODEL-CATALOG.md), generated from sidecars. This file stays a dated audit.

Audit baseline: [d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51), 2026-12-20. Source evidence, not visual inspection. No approved model count is known: the repository has no tracked .blend or .glb model sources/exports at this revision and the binary place/live Studio descendants were not enumerated. Existing model factories create prototypes; approved assets may exist in Studio. The demo-crate is a technical fixture brief, not a confirmed rendered production asset.

## Playable race models (4 definitions and procedural appearance paths)

| Race ID | Health | Speed multiplier | Damage multiplier | Harvest bonus | Art intent |
| --- | ---: | ---: | ---: | ---: | --- |
| Human | 100 | 1.0 | 1.0 | 0 | Blue/brown tunic; steel/silver; brown, black or blonde hair |
| Elf | 80 | 1.25 | 1.0 | 0 | Forest green/brown, pointed ears, long hair, gold; silver/blonde/brown |
| Dwarf | 150 | 0.9 | 1.0 | 1 | Broad silhouette, braided beard, bronze/iron; brown/red/gray |
| Orc | 100 | 1.0 | 1.25 | 0 | Olive skin, tusks, dark hair, leather/fur/iron |

Sources: [src/shared/Eldoria/RaceData.luau](https://github.com/RobWin/eldoria/blob/d3fdf90c4118fa7faee6189aa9e214b0d6516c51/src/shared/Eldoria/RaceData.luau), [src/shared/Eldoria/CreatureFactory.luau](https://github.com/RobWin/eldoria/blob/d3fdf90c4118fa7faee6189aa9e214b0d6516c51/src/shared/Eldoria/CreatureFactory.luau), [src/server/EldoriaRaceSystem.server.luau](https://github.com/RobWin/eldoria/blob/d3fdf90c4118fa7faee6189aa9e214b0d6516c51/src/server/EldoriaRaceSystem.server.luau). Race-specific visual variants are not separate rigged mesh files. No separately authored male/female model is evidenced. Art direction is not an implemented asset.

## Creature models (14 templates, 28 variant keys/combinations)

| Template ID | Variant keys | HP | Damage | Loot key | Source-defined spawn area |
| --- | --- | ---: | ---: | --- | --- |
| Wolf | Gray / Brown | 30 | 6 | WolfPelt | Greenvale meadows |
| WildBoar | Brown / Dark | 45 | 9 | BoarHide | Greenvale meadows |
| Goblin | Green / Olive | 40 | 8 | GoblinTrinket | Goblin Camp |
| Bandit | Brown / Gray | 60 | 12 | BanditCoin | Old Watchtower |
| Skeleton | Aged / Bleached | 55 | 11 | BoneShard | Moon Temple |
| CaveSpider | DarkBrown / Purple | 35 | 7 | SpiderSilk | Moon Temple |
| GiantRat | Gray / Brown | 20 | 4 | RatTail | Old Watchtower |
| Slime | Green / Blue | 25 | 5 | SlimeGel | HomeBase vicinity |
| Mushroom | Red / Brown | 30 | 6 | Glowcap | Deep forest |
| StoneCreature | Granite / Slate | 90 | 14 | StoneShard | Moon Temple |
| Kobold | Brown / Green | 30 | 6 | IronOre | Goblin Camp |
| FireImp | Basalt / Ember | 40 | 10 | ImpAsh | Moon Temple |
| YoungWyvern | Green / Slate | 120 | 18 | WyvernScale | Moon Temple vicinity |
| ForestGuardian | BarkMoss / Elder | 140 | 16 | Elderwood | Silverwood depths |

Source: [src/shared/Eldoria/CreatureFactory.luau](https://github.com/RobWin/eldoria/blob/d3fdf90c4118fa7faee6189aa9e214b0d6516c51/src/shared/Eldoria/CreatureFactory.luau) and [src/server/EldoriaServer.server.luau](https://github.com/RobWin/eldoria/blob/d3fdf90c4118fa7faee6189aa9e214b0d6516c51/src/server/EldoriaServer.server.luau). HP/damage are current source data, not approved balance. Spawn area labels are comments/configuration, not inspected world geometry. Factory uses primitive welded models; approved templates require HumanoidRootPart, Humanoid and Animator. No verified animation rig inventory.

## Equipment models (six tool definitions)

| Item ID | Damage | Harvest bonus | Recipe / acquisition |
| --- | ---: | ---: | --- |
| OldSword | 10 | 0 | Starter weapon; no recipe |
| WoodenSword | 12 | 0 | 4 Wood |
| StoneAxe | 8 | 1 | 3 Stone + 2 Wood |
| StonePickaxe | 7 | 1 | No recipe in current catalog |
| IronSword | 22 | 0 | 3 IronOre + 1 Wood |
| ElderStaff | 26 | 1 | 3 Elderwood + 1 Moonpetal |

Generic fallback creates a primitive Handle and Blade; an approved Tool must provide MeshPart Handle and MeshId. A distinct textured mesh per weapon is not evidenced. Exception (INTERIM): IronSword can show the Blender longsword v3 built at runtime, see [Longsword v3](#longsword-v3-interim-code-mesh) below; the eight enemy weapon rows with a `meshId` in `WeaponDefs` use their uploaded meshes the same way (not seen in Studio). ItemData also defines 18 materials (Wood, Stone, IronOre, Herb, WolfPelt, GoblinTrinket, Elderwood, Moonpetal, Glowcap, BoarHide, BanditCoin, BoneShard, SpiderSilk, RatTail, SlimeGel, StoneShard, ImpAsh, WyvernScale) and 2 consumables (HealingSalve 50 HP, MoonSalve 100 HP), six recipes total. These are logical definitions, not 26 independently modeled meshes.

## World and props

Source-defined pickups: Wood, Stone, Herb, IronOre, Moonpetal, Glowcap; procedural loot chests. Studio snapshot preserves world baseline; references HomeBase, Greenvale, Goblin Camp, Old Watchtower, Moon Temple, Silverwood depths. A named POI is not proof of a castle/terrain model. Inspect Studio hierarchy, model parts, asset IDs, textures, animations and rights before counting actual assets.

## Model lifecycle and missing categories

| Category | Evidence now | Next gate |
| --- | --- | --- |
| Bodies / hair / faces | Race appearance prototypes and approved body/accessory lookup contract | Inspect Studio Bodies/Hair/Faces; authored rig variants, attachments and review |
| Armor / clothing / shields / bows / quivers / bags | Art/design and asset intake contract; no source-defined armor/bow/shield item or committed production mesh verified | Item schema, separate meshes, fitting across four races, test |
| Creature meshes and animations | 14 procedural templates and variants | Audit imported models; author rig and animations; collision and two-client QA |
| Buildings / terrain / vegetation | Studio-owned snapshot; no separate editable mesh catalog verified | Inventory instance tree, modular kit and source ownership |
| Props | Procedural chests and pickups; one demo crate JSON specification | Generate and inspect .blend/GLB/4 previews; import with approval |
| Hosted references | FireImp texture `rbxassetid://243098098` in CreatureFactory | Review rights; enumerate all other asset IDs in live Studio |

Asset catalog intake: stable key, category, source file or Roblox ID, creator, license, review status, rig/material dependencies, triangle budget, preview and test evidence. For an actual model count use approved catalog records, not template names. See [asset pipeline](ASSET-PIPELINE.md) and [local asset stack](LOCAL-ASSET-STACK.md).

## Imported candidate meshes (2026-12-20)

The repository now tracks `assets/source/eldoria-environment-library.blend` with 46 candidate prototype assets, listed in [ENVIRONMENT-SLICE-CATALOG.md](ENVIRONMENT-SLICE-CATALOG.md). They are not approved, not imported into Studio and not referenced by any Luau code.

## Pending animation records (melee combo, 2026-12-20)

Intake fields per [asset pipeline](ASSET-PIPELINE.md). No animation asset exists yet; ids stay empty in `src/shared/Eldoria/MeleeAnimations.luau`. Authoring guide: [melee animation](MELEE-ANIMATION.md).

| Stable key | Category | Source file or Roblox ID | Creator | License | Review status | Rig dependency | Triangle budget | Preview and test evidence |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| anim-sword-combo-1 | Animation (R15, Action) | none | none | none | pending, to be authored in Studio | R15, marker `Hit` | n/a | none |
| anim-sword-combo-2 | Animation (R15, Action) | none | none | none | pending, to be authored in Studio | R15, marker `Hit` | n/a | none |
| anim-sword-combo-3 | Animation (R15, Action) | none | none | none | pending, to be authored in Studio | R15, marker `Hit` | n/a | none |
| anim-axe-combo-1 | Animation (R15, Action) | none | none | none | pending, to be authored in Studio | R15, marker `Hit` | n/a | none |
| anim-axe-combo-2 | Animation (R15, Action) | none | none | none | pending, to be authored in Studio | R15, marker `Hit` | n/a | none |


## Updated tracked asset sources (PR #56)

The original d3fdf90 audit is historical. The repository now includes four race kit .blend sources, an Orc body draft, environment library variants and Greenvale/Silverwood/Ironpeak/Ashlands kits, their JSON specs, generators, and a tracked Studio asset model file. See [character pipeline](CHARACTER-PIPELINE.md), [environment catalog](ENVIRONMENT-SLICE-CATALOG.md) and [asset ID catalog](../assets/catalog/roblox-asset-ids.md). File existence does not establish approval or live import; all body meshes/outfits require actual Studio fit and color checks. Three additional food/water item definitions are logical items, not confirmed unique meshes.

## Longsword v3 (INTERIM code mesh)

| Field | Value |
| --- | --- |
| Item | IronSword only (no new ItemData id) |
| Model asset | 70744798453707 (owner's account upload, ReviewStatus Approved in Studio) |
| MeshPart MeshId | `rbxassetid://140629651417842` |
| Raw MeshSize | 9.5 x 44.781 x 131.5 (28x the studs size), scaled Size 0.339 x 1.599 x 4.696 |
| Source | Blender longsword v3 spec on the unmerged branch feat/weapon-export (cb24504 holds the spec; the exported FBX source commit is not recorded in the asset catalog) |
| Code | `src/server_storage/EldoriaAssets/CodeWeaponMeshes.luau` (numbers), `src/server/CodeWeaponVisual.luau` (preload/get) |
| Status | INTERIM until the item-registry decision (PR 72, Blender session); live permission for the Eldoria experience not verified |

The server loads the mesh once with `AssetService:CreateMeshPartAsync` (one attempt, 15 s timeout, MeshSize checked against the raw size within 2 %); any failure keeps the prototype. Details: [v3 longsword, code mesh path](MELEE-ANIMATION.md#v3-longsword-code-mesh-path).

## Navigation race icons (Image assets, uploaded 2026-12-23)

First-party Blender renders (`tools/gen/nav_icons.py`), uploaded with the owner's explicit yes, moderation Approved: Human `112726368403657`, Elf `89609658122449`, Orc `100663803934310`, Dwarf `103642693639453`. Used only by `src/shared/Eldoria/NavigationIcons.luau`. Catalogued in `assets/catalog/roblox-asset-ids.md`.

## Weapon items from WeaponDefs

52 placeholder items (8 hammers, 8 spears, 22 daggers, 10 swords, 4 axes) are generated from `src/shared/Eldoria/WeaponDefs.luau`; 8 of them (the enemy weapons, see below) have an uploaded mesh id; the other 44 models exist only as local files, are not uploaded and use prototype builds. Asset ids go into the row's `meshId`, see [WEAPON-ITEMS.md](WEAPON-ITEMS.md); its SYNC table maps every model spec and arsenal id to its item id and upload status.

### Uploaded enemy weapon meshes (2026-12-23)

Uploaded with the owner's approval (userId 12232298137), all moderation Approved. Mesh sizes were read in Studio; colour, grip, scale in hand and edge direction are UNVERIFIED in Studio. The server sets the loaded part's Color to white so vertex colours are not multiplied by grey; this also changes IronSword (vertex-coloured).

| Item | Model asset | MeshPart MeshId | Raw MeshSize (studs) | Source |
| --- | --- | --- | --- | --- |
| DaggerGoblin | 125642417276998 | `rbxassetid://96535246178157` | 2.148 x 4.74 x 39 | `eldoria-weapon-dagger-goblin-v1` |
| HammerGoblinClubhammer | 113009747709249 | `rbxassetid://84173325393176` | 19.073 x 12.6 x 70 | `eldoria-weapon-hammer-goblin-clubhammer-v1` |
| DaggerBandit | 128588013119381 | `rbxassetid://113444349209013` | 2.498 x 6.8 x 61.6 | `eldoria-weapon-dagger-bandit-v1` |
| SpearBandit | 122962721141812 | `rbxassetid://130059234091322` | 5.026 x 10.5 x 134.4 | `eldoria-weapon-spear-bandit-v1` |
| SwordUndeadGrave | 129300572612611 | `rbxassetid://128180145116130` | 4.708 x 30 x 112 | `eldoria-weapon-undead-grave-sword-v3` |
| HammerBanditMace | 119668406863516 | `rbxassetid://76557391247461` | 13.2 x 12.135 x 84 | `eldoria-weapon-hammer-bandit-mace-v1` |
| SpearGoblin | 114692217313751 | `rbxassetid://109352758757285` | 7.115 x 11.779 x 134.4 | `eldoria-weapon-spear-goblin-v1` |
| HammerUndeadGravemaul | 77816149344940 | `rbxassetid://117655431926824` | 12.095 x 23.644 x 92.4 | `eldoria-weapon-hammer-undead-gravemaul-v1` |
