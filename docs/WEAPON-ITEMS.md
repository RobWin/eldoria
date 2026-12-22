# Weapon items (hammer, spear, dagger): data, drops, visuals

Status: implemented as code and Lune tests; **nothing verified in Studio**. All stats are placeholders (`statsStatus = "placeholder-playtest-pending"`). Design: docs/WEAPON-ITEM-DESIGN.md.

## What exists

- `src/shared/Eldoria/WeaponDefs.luau`: 36 rows (8 hammers, 8 spears, 20 daggers), validated through `DefinitionRegistry` (`REGISTRY_SPEC`) in the Lune tests; the server runs `WeaponLoot.validate` for enemy drops at start (chests have no such gate). `ItemData` merges them as Tool items (ids like `HammerOrcMaul`, `SpearHuman`, `DaggerBanditBoot`).
- Server damage is `ItemData.Damage` (= `row.damage`: base 16 times a people factor, integer). Every class has the same ratio for now because reach 9 and cooldown 0.6 s are still the same for every tool.
- Stored as data only, NOT applied: `damageMin/Max` (per-hit design range), `cooldown`, `reach`, `minRange`, `guard`, `bonusArmor` (design 7.3). Applying them needs slice 1b (last-swing rule, client send gate, minRange) and 1c (guard).
- Drops (server only, `src/server/WeaponLoot.luau`): Goblin and Kobold drop goblin weapons, Bandit drops bandit weapons, Skeleton drops undead weapons, 6 % per kill; chests carry one weapon group (about 3 %). Weapons are plain definitions (no instances, rarity roll, durability or affixes).
- Hotbar: 6 slots, 3 taken by starter tools; new weapons auto-pin into free slots. Owned tools without a slot are materialised into the Backpack by `EldoriaHotbar.server` (`materialiseOverflow`) so the default Backpack UI, which the client enables on overflow, can equip them; a proper assign UI is issue #93 (UI team). Such spare tools are silent and do not count as equipped for the death rules until used once, so a never-equipped spare drops on death like other unequipped items (a two-handed spare refused by the shield guard may still count as equipped). This overflow path is NOT verified in Studio.
- The bow is unchanged and unreachable.

## Visuals and precedence

Approved Studio template > code mesh (`CodeWeaponMeshes` + `WeaponDefs.codeMeshEntry`) > prototype. Until a `meshId` exists the prototype builds are used (spear, hammer, dagger have simple parts and grips from `WeaponGrips`). Per-item grip roll and animation aliases: `WeaponGrips.byItem`, `MeleeAnimations.itemAnimationType` (both empty).

## How to add the asset id after the upload

1. Upload the **vertex-colour FBX** (`<id>.fbx`), not the `-textured.fbx`: the code-mesh path sets no `SurfaceAppearance`, so a textured-only mesh would look uncoloured. For the textured FBX use an Approved Studio template instead. Uploads are permanent and need the owner's own import.
2. Import scale: 1/28 at import or raw 28x; both sizes are accepted (`expectedMeshSizeAlt`); a mixed size is rejected and the weapon stays on the prototype.
3. In `WeaponDefs.luau` set `meshId = "rbxassetid://<digits>"` on that row. `codeMeshEntry` then provides size, expected mesh size and `gripOffsetStuds`; the server merges it at start. Run `lune run tests/run.luau`.
4. Check in a disposable Studio place: scale, grip, edge direction, collision. Record the asset id with provenance in the asset catalog.

## Not verified

Everything Studio-side: look and grip in hand, welds, swing poses, live drops, spill bags, chests, mesh loading, body clearance of long daggers and wide spear heads.
