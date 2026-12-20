# Inventory, equipment and loadouts

Status: proposed target, not implemented. References: DayZ (clothing/backpack capacity), Diablo II (rectangular inventory and gear slots), Minecraft (stacks and hotbar), Dark and Darker / extraction games (loadout and risk). These are design inspirations, not copied assets or implementations.

## Player loop
Prepare in the protected settlement → equip and pack → explore and collect → choose what fits → extract eligible loot → transfer to stash → craft, repair, trade and prepare again. Only the extraction contract changes secured status. Disconnects follow #1/#3 recovery rules.

## Spatial inventory
A container has width/height; each definition has positive integer width/height, rotatable flag, stack limit and category. Examples (balancing hypotheses): potion 1×1 stack 5; arrows 1×1 stack 30; iron ore 1×1 stack 20; wood 1×2 stack 10; dagger 1×2; helm/shield 2×2; chest armor 2×3; longsword 1×4; longbow/two-hander 2×4; dragon egg 3×3. Equipment normally cannot stack. Items occupy a rectangular grid footprint; rotation exchanges width and height. Deterministic auto-place uses a documented scan order and only allowed orientations. A full grid does not destroy loot.

Base pouch and bags: small 4×3, explorer 6×5, merchant 8×7, enchanted 7×6; all illustrative. Smaller bag swaps must be planned and either fit or fail with no mutation; explicit transfer to authorized stash allowed. No arbitrary nested bags. Personal stash and storage chests expand through play; special resource storage, racks and cabinets are later extensions.

## Equipment and combat
Head (helmet/hood), chest, legs, hands, feet, main hand, off hand, back (bag), belt, neck, two rings, trinket, quiver. Core MVP: armor, hands and back first. One-handed sword + shield allowed; two-handed sword, bow or staff reserves both hands. Race does not lock equipment/profession. Unequipping must fit available storage. Equipped items remain owned unique instances and do not occupy bag cells. Use modular race-compatible visual attachments for all four races; no duplicate Tool authority.

Six hotbar references are a provisional UI limit, not extra item slots. Learned spells persist; initially four active spell slots, with mana, scrolls and magic charges using #9's item lifecycle. Invalid actions consume nothing. Loadout templates refer to actual owned gear and supplies and never create items.

## UI and carrying choices
Desktop: equipment/3D preview, grid and details; touch: tabs, tap select and Move/Equip/Use/Drop, plus rotate/split and quick transfer; gamepad: focus navigation. Compare actual damage/protection/size/rarity/durability/charges/secured state. Local placement prediction is visual only, reconciled to authoritative server revision. Show explicit failure reasons and capacity; no drag-only essential actions. Optional weight and category bags are deferred until grid-only playtests justify them. Weight counts equipped and carried items once; safe return must remain possible.

## Integration and verification
Existing ItemData, EldoriaServer, EldoriaClient and EldoriaPersistence are migration starting points; no second persistent inventory. Pure grid logic is independently testable. Use native Roblox Tool/Accessory, ViewportFrame, input and drag APIs where appropriate; review current official docs and candidate libraries before adoption, including maintenance/license. No dependency on an archived inventory library without reviewed justification. DataStore/persistence remains authoritative; operation IDs and revision validation protect against replay, overlap and partial swaps. Legacy overflow goes into recovery storage. See [requirements](PRD.md), [quality goals](QUALITY-GOALS.md), [solution strategy](SOLUTION-STRATEGY.md#sol-007), [traceability](REQUIREMENTS-TRACEABILITY.md).
