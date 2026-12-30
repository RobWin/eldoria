--!strict
--[[
	Armor drops: pure, server-only selection rules (like WeaponLoot; no Roblox globals, no requires). Lives under
	src/server so weights never replicate (ADR-0006). ALL NUMBERS ARE PLACEHOLDERS until playtests.

	The random numbers `u` in [0, 1) are injected. Rows are walked in the fixed order of ITEMS.
]]

local ArmorLoot = {}

-- { itemId, weight }: helmet, ring and amulet are rarer.
ArmorLoot.ITEMS = {
	{ id = "LeatherCap", weight = 4 },
	{ id = "IronHelm", weight = 2 },
	{ id = "LeatherJerkin", weight = 4 },
	{ id = "PaddedTrousers", weight = 4 },
	{ id = "TravelBoots", weight = 4 },
	{ id = "LeatherGloves", weight = 4 },
	{ id = "CopperRing", weight = 2 },
	{ id = "WardAmulet", weight = 2 },
	{ id = "WoodenShield", weight = 4 },
}

-- Enemy config.Template -> chance per kill to drop one armor piece. Absent templates never drop.
ArmorLoot.DROP_CHANCE = {
	Goblin = 0.05,
	Bandit = 0.05,
	Skeleton = 0.05,
	Kobold = 0.05,
	OrcRaider = 0.05,
	DwarfOutlaw = 0.05,
	ElfRogue = 0.05,
	Zombie = 0.05,
	SkeletonArcher = 0.05,
	OrcShaman = 0.05,
	ShadowCultist = 0.05,
	Necromancer = 0.05,
	AxeKnight = 0.05,
} :: { [string]: number }

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function pick(u: any): string?
	if not isFinite(u) then
		return nil
	end
	local total = 0
	for _, row in ipairs(ArmorLoot.ITEMS) do
		total += row.weight
	end
	local target = math.clamp(u, 0, 1) * total
	local acc = 0
	for _, row in ipairs(ArmorLoot.ITEMS) do
		acc += row.weight
		if target < acc then
			return row.id
		end
	end
	return ArmorLoot.ITEMS[#ArmorLoot.ITEMS].id -- u at the upper edge
end

-- The armor group of the chest table. nil only for an invalid u.
function ArmorLoot.rollChest(u: number): string?
	return pick(u)
end

-- One kill: uChance decides whether armor drops, uPick which piece. nil = none.
function ArmorLoot.rollEnemyDrop(template: any, uChance: number, uPick: number): string?
	local chance = if type(template) == "string" then ArmorLoot.DROP_CHANCE[template] else nil
	if chance == nil or not isFinite(uChance) or uChance >= chance then
		return nil
	end
	return pick(uPick)
end

-- Problems as text; an empty list means every row is an Armor item of `items` (itemId -> def).
function ArmorLoot.validate(items: any): { string }
	local problems: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, row in ipairs(ArmorLoot.ITEMS) do
		local def = if type(items) == "table" then items[row.id] else nil
		if seen[row.id] then
			table.insert(problems, "duplicate id: " .. row.id)
		end
		seen[row.id] = true
		if type(def) ~= "table" then
			table.insert(problems, "unknown item id: " .. row.id)
		elseif def.Type ~= "Armor" then
			table.insert(problems, "not armor: " .. row.id)
		end
		if not isFinite(row.weight) or row.weight <= 0 then
			table.insert(problems, "weight must be positive: " .. row.id)
		end
	end
	for template, chance in pairs(ArmorLoot.DROP_CHANCE) do
		if not isFinite(chance) or chance < 0 or chance > 1 then
			table.insert(problems, "drop chance must be in [0, 1]: " .. template)
		end
	end
	return problems
end

return ArmorLoot
