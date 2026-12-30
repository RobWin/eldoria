--!strict
--[[
	Weapon drops: pure, server-only selection rules. No Roblox globals, no requires; the rows (WeaponDefs.rows) and
	the random numbers `u` in [0, 1) are injected. Lives under src/server so drop chances and weights never
	replicate to clients (ADR-0006). ALL NUMBERS ARE PLACEHOLDERS until playtests.

	Selection: a class (dagger/spear/hammer/sword/axe) is weighted by CLASS_WEIGHTS, and the class weight is shared equally by
	the rows of that class in the pool, so 22 daggers do not crowd out 8 hammers. Classes without a weight (e.g. bow)
	never drop. Rows are walked in input order, so the same u and rows always give the same item.

	Realm flavour: in a realm place the caller passes the people of that realm. Chests then favour its rows inside each
	class (REALM_CHEST_BOOST; the class shares do not move), and a share of the enemy drops (REALM_ENEMY_SHARE) comes
	from its rows. Bandits also carry human weapons everywhere (TEMPLATE_EXTRA_PEOPLE). Elf, dwarf and orc weapons
	drop from their figure enemies (OrcRaider, DwarfOutlaw, ElfRogue) in every place that has them, and from the
	other enemies only in their own realm; chests give every row in every place.

	Class shares hold inside one pool: chests have all five classes (sum 18), an enemy pool only those its people has
	(goblin, undead and elf have no axe: sum 16; bandit has neither sword nor axe: sum 10). The axe weight is 2 because only
	four axes share it: without a realm about 2.8 % per axe (sword 3.3 %, spear 2.1 %, hammer 1.4 %, dagger 1.3 % per
	item). Re-balance when more axes exist.
]]

type Row = { id: string, people: string, weaponType: string, [string]: any }
export type ValidateOptions = {
	classWeights: { [string]: number }?,
	itemExists: ((itemId: string) -> boolean)?,
	realmPools: boolean?, -- true: every realm people needs at least one row that can drop
}

local WeaponLoot = {}

-- Enemy config.Template -> people of the weapons it may carry. Templates that are absent never drop a weapon.
WeaponLoot.TEMPLATE_PEOPLE = {
	Goblin = "goblin",
	Bandit = "bandit",
	Skeleton = "undead",
	Kobold = "goblin", -- no kobold weapons exist
	OrcRaider = "orc",
	DwarfOutlaw = "dwarf",
	ElfRogue = "elf",
	Zombie = "undead",
	SkeletonArcher = "undead",
	OrcShaman = "orc",
	ShadowCultist = "undead", -- no cultist weapons exist
	Necromancer = "undead",
	AxeKnight = "bandit", -- the human people is no enemy people (no drop chance of its own)
} :: { [string]: string }

-- Chance per kill that the enemy drops one weapon.
WeaponLoot.DROP_CHANCE = {
	goblin = 0.06,
	bandit = 0.06,
	undead = 0.06,
	orc = 0.06,
	dwarf = 0.06,
	elf = 0.06,
} :: { [string]: number }

WeaponLoot.CLASS_WEIGHTS = { dagger = 5, spear = 3, hammer = 2, sword = 6, axe = 2 } :: { [string]: number }

-- Peoples that own a realm (PlaceConfig.weaponPeopleOf). Any other realmPeople counts as "no realm".
WeaponLoot.REALM_PEOPLE = { human = true, elf = true, dwarf = true, orc = true } :: { [string]: boolean }

-- Weight of a row of the realm people against the other rows of its class in a realm chest.
WeaponLoot.REALM_CHEST_BOOST = 4

-- Share of the weapon drops of an enemy in a realm that comes from the rows of the realm people.
WeaponLoot.REALM_ENEMY_SHARE = 0.35

-- Second people of a template, in every place: this share of its weapon drops.
WeaponLoot.TEMPLATE_EXTRA_PEOPLE = {
	Bandit = { people = "human", share = 0.4 },
} :: { [string]: { people: string, share: number } }

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

-- peopleMult: factor of the rows of a people inside their class (default 1). It moves weight between the rows of a
-- class, never between classes.
local function pick(rows: { Row }, people: string?, u: number, peopleMult: { [string]: number }?): string?
	if not isFinite(u) then
		return nil
	end
	local function mult(row: Row): number
		return (peopleMult and peopleMult[row.people]) or 1
	end
	local perClass: { [string]: number } = {} -- sum of the factors
	local pool: { Row } = {}
	for _, row in ipairs(rows) do
		local weight = WeaponLoot.CLASS_WEIGHTS[row.weaponType]
		if weight ~= nil and weight > 0 and (people == nil or row.people == people) then
			table.insert(pool, row)
			perClass[row.weaponType] = (perClass[row.weaponType] or 0) + mult(row)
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
		acc += WeaponLoot.CLASS_WEIGHTS[row.weaponType] * mult(row) / perClass[row.weaponType]
		if target < acc then
			return row.id
		end
	end
	return pool[#pool].id -- u at the upper edge / float rounding
end

local function realmOrNil(realmPeople: any): string?
	return if type(realmPeople) == "string" and WeaponLoot.REALM_PEOPLE[realmPeople] then realmPeople else nil
end

-- Whose weapon a carrying enemy drops, by bands of uPeople: [0, realm share) the realm people (only in a realm), the
-- next band the extra people of the template, the rest the people of the template. The bands do not scale: a bandit
-- in the elf, dwarf or orc realm is 35 % local, 40 % human, 25 % bandit; in the human realm both bands are human
-- (75 %); without a realm 40 % human, 60 % bandit. An unusable uPeople gives the people of the template.
local function dropPeople(template: string, realmPeople: any, uPeople: any): string
	local own = WeaponLoot.TEMPLATE_PEOPLE[template]
	if not isFinite(uPeople) or uPeople < 0 then
		return own
	end
	local edge = 0
	local realm = realmOrNil(realmPeople)
	if realm ~= nil then
		edge = WeaponLoot.REALM_ENEMY_SHARE
		if uPeople < edge then
			return realm
		end
	end
	local extra = WeaponLoot.TEMPLATE_EXTRA_PEOPLE[template]
	if extra ~= nil and uPeople < edge + extra.share then
		return extra.people
	end
	return own
end

-- One kill: uChance decides whether a weapon drops, uPeople whose weapon, uPick which one (independent rolls).
-- nil = no weapon. The chance depends on the template only. An alternative people without rows falls back to the
-- people of the template, so a boss (uChance 0) always drops.
function WeaponLoot.rollEnemyDrop(
	template: any,
	rows: { Row },
	uChance: number,
	uPick: number,
	realmPeople: string?,
	uPeople: number?
): string?
	local people = if type(template) == "string" then WeaponLoot.TEMPLATE_PEOPLE[template] else nil
	if people == nil or not isFinite(uChance) then
		return nil
	end
	if uChance >= (WeaponLoot.DROP_CHANCE[people] or 0) then
		return nil
	end
	return pick(rows, dropPeople(template, realmPeople, uPeople), uPick) or pick(rows, people, uPick)
end

-- The weapon group of the chest table: rows of every people, those of the realm people favoured. nil only for an
-- empty pool or an invalid u.
function WeaponLoot.rollChestWeapon(rows: { Row }, u: number, realmPeople: string?): string?
	local realm = realmOrNil(realmPeople)
	return pick(rows, nil, u, if realm ~= nil then { [realm] = WeaponLoot.REALM_CHEST_BOOST } else nil)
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

	local function isShare(n: any): boolean
		return isFinite(n) and n >= 0 and n <= 1
	end
	local boost = WeaponLoot.REALM_CHEST_BOOST
	if not isFinite(boost) or boost <= 0 then
		fail("realm chest boost must be finite and positive")
	end
	local realmShare = WeaponLoot.REALM_ENEMY_SHARE
	if not isShare(realmShare) then
		fail("realm enemy share must be in [0, 1]")
	end
	for template, extra in pairs(WeaponLoot.TEMPLATE_EXTRA_PEOPLE) do
		if WeaponLoot.TEMPLATE_PEOPLE[template] == nil then
			fail("extra people for a template without weapons: " .. template)
		end
		if not isShare(extra.share) then
			fail("extra people share must be in [0, 1]: " .. template)
		elseif isShare(realmShare) and realmShare + extra.share > 1 then
			fail("realm and extra people shares exceed 1: " .. template)
		end
		if (perPeople[extra.people] or 0) == 0 then
			fail("empty extra weapon pool for " .. template .. " (" .. tostring(extra.people) .. ")")
		end
	end
	if options and options.realmPools then
		for people in pairs(WeaponLoot.REALM_PEOPLE) do
			if (perPeople[people] or 0) == 0 then
				fail("empty weapon pool for the realm people " .. people)
			end
		end
	end
	return problems
end

return WeaponLoot
