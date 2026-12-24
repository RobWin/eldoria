--!strict
-- The ONE rule which ItemData weaponTypes are ranged. Pure, no requires, no services.
-- Ranged weapons share the strict bow validation (SurvivorCoreAdapter.weaponFields) and never drop as loot
-- (src/server/WeaponLoot.luau). Toward the vendor Combat every ranged weapon has weaponKind "bow".
local RangedWeapon = {}

function RangedWeapon.isRanged(weaponType: any): boolean
	return weaponType == "bow" or weaponType == "crossbow"
end

return table.freeze(RangedWeapon)
