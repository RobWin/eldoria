--!strict
--[[
	Loot of the containers inside houses: pure, server-only rules (like WeaponLoot; no Roblox globals, no requires), so
	the chances never replicate (ADR-0006). ALL NUMBERS ARE PLACEHOLDERS until playtests.
	One fill: 35 % empty, 55 % one common item, 9 % two common items, 1 % one weapon or armor piece.
]]

export type Roll = { itemId: string, count: number }

local HouseLootRules = {}

HouseLootRules.EMPTY = 0.35
HouseLootRules.ONE_COMMON = 0.55
HouseLootRules.TWO_COMMON = 0.09 -- the rest (1 %) is the rare find

-- { itemId, min, max, weight }: only items of rarity Common.
HouseLootRules.COMMON = {
	{ "Wood", 1, 3, 30 },
	{ "Stone", 1, 3, 20 },
	{ "Herb", 1, 2, 25 },
	{ "IronOre", 1, 1, 15 },
	{ "GoblinTrinket", 1, 1, 10 },
} :: { { any } }

function HouseLootRules.common(rng: () -> number): Roll
	local total = 0
	for _, row in ipairs(HouseLootRules.COMMON) do
		total += row[4]
	end
	local target, sum = rng() * total, 0
	local chosen = HouseLootRules.COMMON[1]
	for _, row in ipairs(HouseLootRules.COMMON) do
		sum += row[4]
		if target < sum then
			chosen = row
			break
		end
	end
	local low, high = chosen[2], chosen[3]
	return { itemId = chosen[1], count = math.min(low + math.floor(rng() * (high - low + 1)), high) }
end

-- The content of one container until its refill; {} = empty. rare() returns a weapon or armor id, or nil when its pool
-- is empty (then one common item).
function HouseLootRules.rolls(rng: () -> number, rare: () -> string?): { Roll }
	local u = rng()
	local one = HouseLootRules.EMPTY + HouseLootRules.ONE_COMMON
	if u < HouseLootRules.EMPTY then
		return {}
	elseif u < one then
		return { HouseLootRules.common(rng) }
	elseif u < one + HouseLootRules.TWO_COMMON then
		return { HouseLootRules.common(rng), HouseLootRules.common(rng) }
	end
	local itemId = rare()
	return { if itemId ~= nil then { itemId = itemId, count = 1 } else HouseLootRules.common(rng) }
end

-- Kinds of hand-placed containers (attribute ContainerKind) that can hold gear, like the containers in houses.
HouseLootRules.GEAR_KINDS = {
	chest = true,
	crate = true,
	barrel = true,
	cupboard = true,
	drawers = true,
	wardrobe = true,
	trunk = true,
	rack = true,
	weapon_rack = true,
	armor_stand = true,
} :: { [string]: boolean }

-- The same fill for a hand-placed container. Any other or unknown kind (sack, shelf, basket) never holds gear.
function HouseLootRules.rollsFor(kind: any, rng: () -> number, rare: () -> string?): { Roll }
	local gear = type(kind) == "string" and HouseLootRules.GEAR_KINDS[string.lower(kind)] == true
	return HouseLootRules.rolls(
		rng,
		if gear
			then rare
			else function(): string?
				return nil
			end
	)
end

return HouseLootRules
