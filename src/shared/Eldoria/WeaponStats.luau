--!strict
--[[
	Effective melee stats of a WeaponDefs row: reach, cooldown and damage per hit. Pure, no requires, no Roblox globals.
	ItemData passes this module to WeaponDefs.toItem, so the item fields (weaponRange, weaponCooldown, Damage) are the one
	source that the server (SurvivorCoreAdapter), the client send gate and the tooltip read. PLACEHOLDER values until
	playtests, docs/WEAPON-ITEM-DESIGN.md 7.3.

	The class damage index lives here as a table, although slice 1b of the design says "no code constants": it is one
	value per class, not per row, and row.damage stays the sword-equivalent base that people quality is tuned with.
]]

export type Row = { weaponType: string, damage: number, reach: number?, cooldown: number? }

local WeaponStats = {}

WeaponStats.DEFAULT_REACH = 9 -- studs, as SurvivorCoreAdapter.MELEE_RANGE
WeaponStats.DEFAULT_COOLDOWN = 0.6 -- seconds, as SurvivorCoreAdapter.MELEE_COOLDOWN
WeaponStats.MIN_REACH = 3
WeaponStats.MAX_REACH = 12
WeaponStats.MIN_COOLDOWN = 0.35
WeaponStats.MAX_COOLDOWN = 1.2

-- Design 7.3: target DPS index of the class (sword 1.667) x its cooldown.
WeaponStats.CLASS_DAMAGE = {
	dagger = 0.825,
	sword = 1,
	axe = 1.167,
	hammer = 1.583,
	spear = 1.275,
} :: { [string]: number }

-- The value inside [min, max]; the second result says why it is not the given one: "default" | "min" | "max".
local function bounded(value: any, default: number, min: number, max: number): (number, string?)
	if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
		return default, "default"
	elseif value < min then
		return min, "min"
	elseif value > max then
		return max, "max"
	end
	return value, nil
end

function WeaponStats.meleeReach(row: Row): (number, string?)
	return bounded(row.reach, WeaponStats.DEFAULT_REACH, WeaponStats.MIN_REACH, WeaponStats.MAX_REACH)
end

function WeaponStats.meleeCooldown(row: Row): (number, string?)
	return bounded(
		row.cooldown,
		WeaponStats.DEFAULT_COOLDOWN,
		WeaponStats.MIN_COOLDOWN,
		WeaponStats.MAX_COOLDOWN
	)
end

-- Damage per hit as an integer >= 1; an unknown class counts as a sword.
function WeaponStats.meleeDamage(row: Row): number
	local mult = WeaponStats.CLASS_DAMAGE[row.weaponType] or 1
	return math.max(1, math.floor(row.damage * mult + 0.5))
end

return WeaponStats
