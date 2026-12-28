---
id: "BB-022"
type: "building-block"
title: "Creature model factory and archetypes"
status: "draft"
created: "2026-12-20"
updated: "2026-12-28"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","models","current-architecture"]
parent: "[[BB-004-shared-definitions-and-procedural-models]]"
drivers: ["[[FR-002-explore-connected-fantasy-regions]]","[[FR-032-communicate-hostile-attacks-and-combat-outcomes]]","[[FR-045-render-equipped-items-on-all-four-races]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]","[[QR-017-playable-client-frame-rate]]"]
decisions: []
uses: ["[[EIF-003-roblox-asset-service]]"]
location: "src/shared/Eldoria/CreatureFactory.luau: ENEMY_TEMPLATES, BuildEnemy; src/server/EldoriaServer.server.luau; src/server/FigureLibrary.luau: RACES, variantFor, ENEMY_KITS, enemyModel; src/server/RobeliorRaceFigureManifest.luau; src/server/BanditFigureManifest.luau; src/server/KitManifestRobeliorHumanM.luau"
state: "current"
superseded-by: 
---

# Creature model factory and archetypes

## Purpose / Responsibility

14 template IDs, each with two numeric variant mappings, make 28 defined visual combinations (not 28 separate mesh files). Primitive Parts/welds and Humanoid fallback; authored Animator-equipped templates can be loaded via the asset library. Stats/spawn data live in EldoriaServer. No runtime or animation validation inferred.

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

OrcRaider, DwarfOutlaw and ElfRogue wear the uploaded Robelior orc, dwarf and elf man (src/server/RobeliorRaceFigureManifest.luau); without its asset the enemy shows the factory model.

Bandit and Bandit Captain wear one of six uploaded Robelior bandit figures (src/server/BanditFigureManifest.luau), chosen from the spawn seed among the loaded ones. While none is built, they wear the Robelior human kit that the male human player wears: src/server/FigureLibrary.luau picks face, beard, hairstyle, skin tone and hair colour from the spawn seed, puts on the knight outfit in a dark brown tint and builds a new rigid R15 model per spawn. If the kit does not load or does not match its manifests, the factory variants above are used. Lune tests (FigureLibraryCases) against fakes; UNVERIFIED in Studio.

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/shared/Eldoria/CreatureFactory.luau: ENEMY_TEMPLATES, BuildEnemy; src/server/EldoriaServer.server.luau; src/server/FigureLibrary.luau: RACES, variantFor, ENEMY_KITS, enemyModel; src/server/RobeliorRaceFigureManifest.luau; src/server/BanditFigureManifest.luau; src/server/KitManifestRobeliorHumanM.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
