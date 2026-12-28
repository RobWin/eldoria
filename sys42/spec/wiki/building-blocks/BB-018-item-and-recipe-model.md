---
id: "BB-018"
type: "building-block"
title: "Item and recipe model"
status: "draft"
created: "2026-12-20"
updated: "2026-12-25"
sources: ["[[SRC-006-repository-architecture-and-model-inventory-baseline]]"]
related: []
tags: ["building-block","inventory","current-architecture"]
parent: "[[BB-004-shared-definitions-and-procedural-models]]"
drivers: ["[[FR-005-identify-and-own-equipment]]","[[FR-006-use-equipment-with-meaningful-lifecycles]]","[[FR-007-earn-gold-and-craft-equipment]]","[[FR-015-define-spatial-item-metadata-and-migrate-inventories]]","[[FR-038-craft-items-with-explicit-recipe-inputs]]","[[QR-001-conserve-items-and-gold]]"]
decisions: []
uses: []
location: "src/shared/Eldoria/ItemData.luau; src/shared/Eldoria/WeaponStats.luau; src/shared/Eldoria/ShieldDefs.luau; src/server/WeaponInstances.luau; src/server/RepairService.luau; src/shared/Eldoria/WeaponConditionProtocol.luau; src/shared/Eldoria/WeaponConditionOutbox.luau; src/shared/Eldoria/WeaponConditionState.luau; src/shared/Eldoria/WeaponConditionView.luau; src/client/WeaponConditionClient.luau"
state: "current"
superseded-by: 
---

# Item and recipe model

## Purpose / Responsibility

107 item definitions: 18 materials, 65 tools (13 hand-made, 52 generated weapon rows in WeaponDefs), 7 consumables, 13 armor pieces, 4 ammunition; 14 recipes, 5 of them with a `workbenchLevel` ([[BB-011-gathering-and-crafting]]) (WoodenShield from 6 Wood is the first craftable armor piece; its `canBlock` flag allows the shield block, BB-053). The Shortbow, the HuntingCrossbow and the ammunition (Arrow, WarArrow, FireArrow, CrossbowBolt; type Ammo) have placeholder values: no recipe, loot, starter or shop source grants them, only the Studio-only bow test kit (src/server/EldoriaBowTestKit.server.luau, Lune only, not run in Studio). No bow fires WarArrow or FireArrow yet. Ammunition carries an optional ammoDrag (0 to 0.01 per stud), 0 on every item. Type keys Material/Tool/Consumable/Armor/Ammo, color, descriptions, damage/harvest/healing. Reach, cooldown and damage of the 52 weapon rows come from the pure src/shared/Eldoria/WeaponStats.luau (per-class placeholder values, balance unverified in Studio); hand-made tools keep 9 studs and 0.6 s. No persisted unique item instances, grid metadata, rarity schema or durability/charge fields in the item model yet; the server keeps session-only rarity, damage and condition records for the 52 weapon rows, carried between places and worn by melee hits (src/server/WeaponInstances.luau). Each held record is bound to one inventory stack for the session; the binding ends with the stack and is not a durable identity (#12). Dropping a stack removes its own record, every other removal the worst one. The owning client receives rarity, durability and rolled damage of the held records per itemId, and rarity and durability per inventory stack (WeaponCondition message). The inventory grid shows the record of each cell (a rarity only when it holds for every unit and the wear only for a single unit when the server sends no data per stack); the hotbar and the main hand on the character sheet show the best record, which is also the one a hit uses; the own items in the loot window follow the rarity rule of the grid and those in the settlement chest panel the records of their carried stacks, without wear (src/shared/Eldoria/WeaponConditionView.luau). Weapons in a container or in the chest show no rarity. Shields (src/shared/Eldoria/ShieldDefs.luau, the WoodenShield and four race shields, placeholder durability) use the same records without a damage: rarity sets only the durability, each blocked hit wears the worn shield (BB-053), the record of the worn piece stays bound to its instance id and is never taken by another removal, and the equipment panel shows its rarity and wear. Shields have their own record budget of 32 beside the 64 of the weapons. The consumable RepairKit (placeholder recipe 2 Wood and 1 IronOre) restores half of the maximum durability of the weapon in the inventory or worn shield with the lowest durability share (RepairService, WeaponInstances.repair); gold repair is not wired, there is no wallet. Gold is the material BanditCoin (display name Gold); there is no second coin. Lune-tested, not run in Studio; magical charges are not shown, so FR-039 stays open.

The new BowElfYew, BowOrcHorn, CrossbowDwarfHeavy, StaffElfMoonwood, StaffHumanArchmage and the four race shields are placeholders without recipe, loot or shop; only the Studio-only weapon picker (key U, src/server/EldoriaTestPicker.server.luau) grants them.

## Interfaces

No additional static block dependency is recorded.

## Evidence and location

- Architecture state: **current**. Current means present in tracked source or configured workflow, not fully runtime-tested.
- Location: src/shared/Eldoria/ItemData.luau; src/shared/Eldoria/WeaponStats.luau; src/shared/Eldoria/ShieldDefs.luau; src/server/WeaponInstances.luau; src/server/RepairService.luau; src/shared/Eldoria/WeaponConditionProtocol.luau; src/shared/Eldoria/WeaponConditionOutbox.luau; src/shared/Eldoria/WeaponConditionState.luau; src/shared/Eldoria/WeaponConditionView.luau; src/client/WeaponConditionClient.luau.
- Audit baseline: [commit d3fdf90](https://github.com/RobWin/eldoria/commit/d3fdf90c4118fa7faee6189aa9e214b0d6516c51).

## Quality / Performance

See linked drivers. No new gameplay or art verification is claimed by this documentation change.
