---
id: "BB-024"
type: "building-block"
title: "Weapon tool and item visual prototypes"
status: "draft"
created: "2026-12-20"
updated: "2026-12-23"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","equipment","current-architecture"]
parent: "[[BB-006-visual-asset-intake-and-model-library]]"
drivers: ["[[FR-019-equip-weapons-armor-and-accessories]]","[[FR-039-show-remaining-durability-and-magical-uses]]","[[FR-044-enforce-equipment-slot-and-hand-compatibility]]","[[QR-011-keep-equipment-visuals-and-actions-consistent]]"]
decisions: []
uses: ["[[BB-018-item-and-recipe-model]]","[[BB-023-approved-asset-lookup-and-attachment-contract]]"]
location: "src/server/EldoriaServer.server.luau: makeToolInstance, attachEnemyWeapon; src/server/EnemyWeapons.luau; ItemData; src/shared/Eldoria/WeaponDefs.luau: prototypeParts; src/shared/Eldoria/RangedWeaponParts.luau"
state: "current"
superseded-by: 
---

# Weapon tool and item visual prototypes

## Purpose / Responsibility

Sixty item-backed tool definitions: eight hand-made (Shortbow and HuntingCrossbow: placeholder values, granted only by the Studio-only bow test kit, no authored model wired) and 52 generated hammer/spear/dagger/sword/axe placeholders from WeaponDefs with prototype builds; the bow and crossbow get prototype parts from RangedWeaponParts (placeholder shapes, Lune-tested, not seen in Studio; no WeaponDefs rows); generic primitive Handle/Blade fallback unless a reviewed Tool template is supplied. INTERIM: IronSword and the eight enemy weapon rows with a meshId (DaggerGoblin, HammerGoblinClubhammer, DaggerBandit, SpearBandit, SwordUndeadGrave, HammerBanditMace, SpearGoblin, HammerUndeadGravemaul) may instead get a code-built Handle from an uploaded Blender mesh (EldoriaVisualStatus=CodeMesh), for player tools and enemies, once the server preloaded it; before that, or after a failed or timed-out load, the prototype is used. Studio evidence for the prototype geometry does not cover this mesh. Humanoid enemies built by CreatureFactory hold the same visuals (EnemyWeapons maps enemy and boss names to weapon items; look only, UNVERIFIED in Studio). The enemy weapon meshes are uploaded and Approved but UNVERIFIED in Studio beyond their sizes (colour, grip, scale in hand, edge); bow, shield, armor, quiver, backpack and race-specific weapon sets are target content.

| Item ID | Damage | Harvest bonus | Recipe / acquisition |
| --- | ---: | ---: | --- |
| OldSword | 10 | 0 | Starter weapon; no recipe |
| WoodenSword | 12 | 0 | 4 Wood |
| StoneAxe | 8 | 1 | 3 Stone + 2 Wood |
| StonePickaxe | 7 | 1 | No recipe in current catalog |
| IronSword | 22 | 0 | 3 IronOre + 1 Wood |
| ElderStaff | 26 | 1 | 3 Elderwood + 1 Moonpetal |
| Shortbow | 10 (placeholder) | 0 | None (Studio test kit only) |
| HuntingCrossbow | 18 (placeholder) | 0 | None (Studio test kit only) |

## Interfaces

Static dependencies are listed in the native white-box projection.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/server/EldoriaServer.server.luau: makeToolInstance, attachEnemyWeapon; src/server/EnemyWeapons.luau; ItemData; src/shared/Eldoria/WeaponDefs.luau: prototypeParts; src/shared/Eldoria/RangedWeaponParts.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
