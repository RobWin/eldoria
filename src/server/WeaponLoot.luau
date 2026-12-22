--!strict
--[[
	Weapon drops: pure, server-only selection rules. No Roblox globals, no requires; the rows (WeaponDefs.rows) and
	the random numbers `u` in [0, 1) are injected. Lives under src/server so drop chances and weights never
	replicate to clients (ADR-0006). ALL NUMBERS ARE PLACEHOLDERS until playtests.

	Selection: a class (dagger/spear/hammer/sword/axe) is weighted by CLASS_WEIGHTS, and the class weight is shared equally by
	the rows of that class in the pool, so 22 daggers do not crowd out 8 hammers. Classes without a weight (e.g. bow)
	never drop. Rows are walked in input order, so the same u and rows always give the same item.

	Human, elf, dwarf and orc weapons have no enemy that maps to those peoples: they come from chests only (all axes, and
	SwordOrcSlab and the other human/elf/dwarf/orc swords). Goblin and undead enemies now carry swords (SwordGoblinScrap,
	SwordGoblinRusty, SwordUndeadGrave) beside their other classes. The axe weight is 2 because few axes share it: with 4
	each axe would be 10 % of all chest weapons against about 1 % per dagger. With 2 of 18 and four axes it is about
	2.8 % per axe (sword 3.3 %, spear 2.1 %, hammer 1.4 %, dagger 1.3 % per item). Re-balance when more axes exist.
]]

type Row = { id: string, people: string, weaponType: string, [string]: any }
export type ValidateOptions = {
	classWeights: { [string]: number }?,
	itemExists: ((itemId: string) -> boolean)?,
}

local WeaponLoot = {}

-- Enemy config.Template -> people of the weapons it may carry. Templates that are absent never drop a weapon.
WeaponLoot.TEMPLATE_PEOPLE = {
	Goblin = "goblin",
	Bandit = "bandit",
	Skeleton = "undead",
	Kobold = "goblin", -- no kobold weapons exist
} :: { [string]: string }

-- Chance per kill that the enemy drops one weapon.
WeaponLoot.DROP_CHANCE = {
	goblin = 0.06,
	bandit = 0.06,
	undead = 0.06,
} :: { [string]: number }

WeaponLoot.CLASS_WEIGHTS = { dagger = 5, spear = 3, hammer = 2, sword = 6, axe = 2 } :: { [string]: number }

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function pick(rows: { Row }, people: string?, u: number): string?
	if not isFinite(u) then
		return nil
	end
	local perClass: { [string]: number } = {}
	local pool: { Row } = {}
	for _, row in ipairs(rows) do
		local weight = WeaponLoot.CLASS_WEIGHTS[row.weaponType]
		if weight ~= nil and weight > 0 and (people == nil or row.people == people) then
			table.insert(pool, row)
			perClass[row.weaponType] = (perClass[row.weaponType] or 0) + 1
		end
	end
	if #pool == 0 then
		return nil
	end
	local total = 0
	for weaponType in pairs(perClass) do
		total += WeaponLoot.CLASS_WEIGHTS[weaponType]
	end
	local target = math.clamp(u, 0, 1) * total
	local acc = 0
	for _, row in ipairs(pool) do
		acc += WeaponLoot.CLASS_WEIGHTS[row.weaponType] / perClass[row.weaponType]
		if target < acc then
			return row.id
		end
	end
	return pool[#pool].id -- u at the upper edge / float rounding
end

-- One kill: uChance decides whether a weapon drops, uPick (an independent roll) which one. nil = no weapon.
function WeaponLoot.rollEnemyDrop(template: any, rows: { Row }, uChance: number, uPick: number): string?
	local people = if type(template) == "string" then WeaponLoot.TEMPLATE_PEOPLE[template] else nil
	if people == nil or not isFinite(uChance) then
		return nil
	end
	if uChance >= (WeaponLoot.DROP_CHANCE[people] or 0) then
		return nil
	end
	return pick(rows, people, uPick)
end

-- The weapon group of the chest table: rows of every people. nil only for an empty pool or an invalid u.
function WeaponLoot.rollChestWeapon(rows: { Row }, u: number): string?
	return pick(rows, nil, u)
end

-- Problems as text; an empty list means the rows and the tables above are usable. isRanged is required
-- (RangedWeapon.isRanged, injected because this module has no requires): ranged weapons never drop.
function WeaponLoot.validate(
	rows: { Row },
	isRanged: (weaponType: any) -> boolean,
	options: ValidateOptions?
): { string }
	local problems: { string } = {}
	local function fail(message: string)
		table.insert(problems, message)
	end
	local weights = (options and options.classWeights) or WeaponLoot.CLASS_WEIGHTS
	local itemExists = options and options.itemExists

	local sum = 0
	for weaponType, weight in pairs(weights) do
		if isRanged(weaponType) then
			fail("class weight for " .. weaponType .. " is not allowed")
		end
		if not isFinite(weight) or weight < 0 then
			fail("class weight must be finite and non-negative: " .. weaponType)
		else
			sum += weight
		end
	end
	if sum <= 0 then
		fail("sum of class weights must be positive")
	end

	local seen: { [string]: boolean } = {}
	local perPeople: { [string]: number } = {}
	for index, row in ipairs(rows) do
		local id: any = row.id
		if type(id) ~= "string" or id == "" then
			fail("row " .. index .. " has no id")
			continue
		end
		if seen[id] then
			fail("duplicate id: " .. id)
		end
		seen[id] = true
		if itemExists and not itemExists(id) then
			fail("unknown item id: " .. id)
		end
		if isRanged(row.weaponType) then
			fail("ranged weapons must not drop: " .. id)
		elseif weights[row.weaponType] == nil then
			fail("no class weight for " .. tostring(row.weaponType) .. ": " .. id)
		elseif isFinite(weights[row.weaponType]) and weights[row.weaponType] > 0 then
			perPeople[row.people] = (perPeople[row.people] or 0) + 1
		end
	end

	for template, people in pairs(WeaponLoot.TEMPLATE_PEOPLE) do
		if (perPeople[people] or 0) == 0 then
			fail("empty weapon pool for " .. template .. " (" .. people .. ")")
		end
		local chance = WeaponLoot.DROP_CHANCE[people]
		if not isFinite(chance) or chance < 0 or chance > 1 then
			fail("drop chance must be in [0, 1]: " .. people)
		end
	end
	return problems
end

return WeaponLoot
