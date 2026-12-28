--!strict
-- The ONE rule which ItemData weaponTypes are ranged. Pure, no requires, no services.
-- Ranged weapons share the strict bow validation (SurvivorCoreAdapter.weaponFields) and never drop as loot
-- (src/server/WeaponLoot.luau). Toward the vendor Combat every ranged weapon has weaponKind "bow".
local RangedWeapon = {}

function RangedWeapon.isRanged(weaponType: any): boolean
	return weaponType == "bow" or weaponType == "crossbow"
end

-- Attributes on the Player, one per ranged weaponType: the arrow and the bolt last taken from the Studio-only weapon
-- picker. Only the server writes them.
RangedWeapon.AMMO_ATTRIBUTES = table.freeze({ bow = "EldoriaTestArrow", crossbow = "EldoriaTestBolt" })

-- Folder in ReplicatedStorage with one mesh part per ammo id, filled by the server as the meshes load.
RangedWeapon.AMMO_MESHES = "EldoriaAmmoMeshes"

-- The ammunition of a ranged item: `chosen` when it names an Ammo item made for this weaponType, else its weaponAmmo.
function RangedWeapon.ammoOf(items: { [string]: any }, item: any, chosen: any): string?
	if type(item) ~= "table" then
		return nil
	end
	local ammo = if type(chosen) == "string" then items[chosen] else nil
	if ammo and ammo.Type == "Ammo" and ammo.ammoFor ~= nil and ammo.ammoFor == item.weaponType then
		return chosen
	end
	return item.weaponAmmo
end

return table.freeze(RangedWeapon)
