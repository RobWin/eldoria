--!strict
--[[
	Runtime side of the modular character kit (docs/CHARACTER-VARIANTS.md "Runtime kit"): picks a baked preset and turns
	it into a wear plan. Pure: no Instances, no math.random. The data comes from tools/kit-bake.mjs; nothing composes here.

	recipe(race, seed, role?)  -> recipe | nil, reason    same input, same preset
	enemy(race, seed, filter?) -> recipe | nil, reason    filter: role, weaponClass, faction; never the hero of the race, so a
	                              role only the hero has gives nil. Commoners have no faction: without a filter they are
	                              in the pool too.
	preset(id)                 -> recipe | nil, reason
	hero(race)                 -> recipe | nil, reason
	plan(recipe, options?)     -> plan | nil, reason      options.playerSafe: only body, face, hair and underclothes
	                              (equipment is shown by the inventory). Presets with a hook, a peg or skin painted as
	                              cloth have no player-safe form, nor do orcs without underclothes on LowerTorso and, with
	                              a female torso, on UpperTorso. No orc underclothes cover the UpperTorso, so female orcs
	                              are always refused.
	Layers with looks carry a look id; the texture behind it is the wearer's business. rank and combatRole of a recipe are
	hints, src/server/EnemyStats.luau decides.
	Vectors are { x, y, z } in studs, relative to the centre of the mesh. Plans share tables with the data: read only.
]]

local Data = require(script.Parent.CharacterKitData) :: any

export type Vec = { number }
export type Recipe = {
	id: string,
	race: string,
	role: string,
	weaponId: string?,
	weaponClass: string?,
	faction: string?,
	rank: string?,
	combatRole: string?,
}
export type EnemyFilter = { role: string?, weaponClass: string?, faction: string? }
export type PartPlan = { key: string, size: Vec, attachments: { [string]: Vec } }
export type LayerPlan = { part: string, slot: string, key: string, look: string?, size: Vec, offset: Vec }
export type Plan = {
	id: string,
	race: string,
	hipHeight: number,
	parts: { [string]: PartPlan },
	layers: { LayerPlan },
}

local CharacterKit = {}

CharacterKit.PARTS = {
	"Head",
	"UpperTorso",
	"LowerTorso",
	"LeftUpperArm",
	"LeftLowerArm",
	"LeftHand",
	"LeftUpperLeg",
	"LeftLowerLeg",
	"LeftFoot",
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
	"RightUpperLeg",
	"RightLowerLeg",
	"RightFoot",
}
local KNOWN_PARTS: { [string]: boolean } = {}
for _, part in CharacterKit.PARTS do
	KNOWN_PARTS[part] = true
end

-- Slots a player may wear outside the inventory; every slot not listed is dropped. Human faces are head meshes and
-- human underclothes are painted on the body, so neither has a layer. Orc faces are tusks and marks.
local PLAYER_SLOTS: { [string]: { [string]: boolean } } = {
	human = { body = true, hair = true, beard = true },
	orc = { hair = true, beard = true, tusks = true, facemark = true, underclothes = true },
}
local NEEDS_UNDERCLOTHES: { [string]: boolean } = { orc = true }

local function finite(x: any): boolean
	return type(x) == "number" and x == x and math.abs(x) < math.huge
end

local function isVec(v: any): boolean
	return type(v) == "table" and #v == 3 and finite(v[1]) and finite(v[2]) and finite(v[3])
end

local function isSize(v: any): boolean
	return isVec(v) and v[1] > 0 and v[2] > 0 and v[3] > 0
end

local function toRecipe(race: string, entry: any): Recipe
	return {
		id = entry.id,
		race = race,
		role = entry.role,
		weaponId = entry.weaponId,
		weaponClass = entry.weaponClass,
		faction = entry.faction,
		rank = entry.rank,
		combatRole = entry.combatRole,
	}
end

local function find(id: any): (string?, any)
	for race, kit in Data.races do
		for _, entry in kit.presets do
			if entry.id == id then
				return race, entry
			end
		end
	end
	return nil, nil
end

function CharacterKit.preset(id: string): (Recipe?, string?)
	local race, entry = find(id)
	if race == nil then
		return nil, "unknown preset " .. tostring(id)
	end
	return toRecipe(race, entry), nil
end

function CharacterKit.hero(race: string): (Recipe?, string?)
	local kit = Data.races[race]
	if kit == nil or kit.hero == nil then
		return nil, "no hero for race " .. tostring(race)
	end
	return CharacterKit.preset(kit.hero)
end

local FILTERS = { "role", "weaponClass", "faction" }

local function choose(race: string, seed: number, filter: any, withHero: boolean): (Recipe?, string?)
	local kit = Data.races[race]
	if kit == nil then
		return nil, "unknown race " .. tostring(race)
	end
	if not finite(seed) then
		return nil, "seed is not a finite number"
	end
	local pool = {}
	for _, entry in kit.presets do
		local fits = withHero or entry.id ~= kit.hero
		for _, name in FILTERS do
			fits = fits and (filter[name] == nil or entry[name] == filter[name])
		end
		if fits then
			table.insert(pool, entry)
		end
	end
	if #pool == 0 then
		local wanted = {}
		for _, name in FILTERS do
			if filter[name] ~= nil then
				table.insert(wanted, name .. " " .. tostring(filter[name]))
			end
		end
		local kind = if withHero then " preset" else " enemy preset"
		local with = if #wanted > 0 then " with " .. table.concat(wanted, ", ") else ""
		return nil, "no " .. race .. kind .. with
	end
	-- Two Lehmer steps spread neighbouring seeds; every product stays below 2^53.
	local state = math.floor(seed) % 2147483646 + 1
	state = state * 48271 % 2147483647
	state = state * 48271 % 2147483647
	return toRecipe(race, pool[state % #pool + 1]), nil
end

function CharacterKit.recipe(race: string, seed: number, role: string?): (Recipe?, string?)
	return choose(race, seed, { role = role }, true)
end

function CharacterKit.enemy(race: string, seed: number, filter: EnemyFilter?): (Recipe?, string?)
	return choose(race, seed, filter or {}, false)
end

function CharacterKit.plan(recipe: Recipe?, options: { playerSafe: boolean? }?): (Plan?, string?)
	if type(recipe) ~= "table" then
		return nil, "no recipe"
	end
	local race, entry = find(recipe.id)
	if race == nil or entry == nil then
		return nil, "unknown preset " .. tostring(recipe.id)
	end
	local playerSafe = options ~= nil and options.playerSafe == true
	local function fail(reason: string): (Plan?, string?)
		return nil, entry.id .. ": " .. reason
	end
	local kit = Data.races[race]
	local allowed = PLAYER_SLOTS[race]
	if playerSafe and allowed == nil then
		return fail("no player slots for race " .. race)
	end
	if not finite(entry.hipHeight) or entry.hipHeight <= 0 then
		return fail("bad hip height")
	end

	local parts: { [string]: PartPlan } = {}
	local female = false
	for _, index in entry.parts do
		local base = kit.bases[index]
		if base == nil or type(base.key) ~= "string" then
			return fail("missing base mesh " .. tostring(index))
		end
		if not KNOWN_PARTS[base.part] then
			return fail("unknown part " .. tostring(base.part))
		end
		if parts[base.part] ~= nil then
			return fail("two base meshes on " .. base.part)
		end
		if playerSafe and base.unsafe ~= nil then
			return fail("not player-safe, " .. base.unsafe .. " on " .. base.part)
		end
		if not isSize(base.size) or type(base.attachments) ~= "table" then
			return fail("bad size or attachments of " .. base.key)
		end
		for name, at in base.attachments do
			if not isVec(at) then
				return fail("bad " .. name .. " of " .. base.key)
			end
		end
		female = female or base.female == true -- set on UpperTorso only
		parts[base.part] = { key = base.key, size = base.size, attachments = base.attachments }
	end
	for _, part in CharacterKit.PARTS do
		if parts[part] == nil then
			return fail("no base mesh on " .. part)
		end
	end

	local layers: { LayerPlan } = {}
	local covered: { [string]: boolean } = {}
	for _, index in entry.layers do
		local layer = kit.layers[index]
		if layer == nil or type(layer.key) ~= "string" or type(layer.slot) ~= "string" then
			return fail("missing layer " .. tostring(index))
		end
		if not KNOWN_PARTS[layer.part] then
			return fail("unknown part " .. tostring(layer.part))
		end
		if not isSize(layer.size) or not isVec(layer.offset) then
			return fail("bad size or offset of " .. layer.key)
		end
		if layer.look ~= nil and (kit.looks == nil or kit.looks[layer.look] == nil) then
			return fail("unknown look " .. tostring(layer.look) .. " of " .. layer.key)
		end
		if not playerSafe or allowed[layer.slot] then
			if layer.slot == "underclothes" then
				covered[layer.part] = true
			end
			table.insert(layers, {
				part = layer.part,
				slot = layer.slot,
				key = layer.key,
				look = layer.look,
				size = layer.size,
				offset = layer.offset,
			})
		end
	end
	if playerSafe and NEEDS_UNDERCLOTHES[race] then
		if not covered.LowerTorso then
			return fail("not player-safe, no underclothes on LowerTorso")
		end
		if female and not covered.UpperTorso then
			return fail("not player-safe, no underclothes on UpperTorso")
		end
	end
	return { id = entry.id, race = race, hipHeight = entry.hipHeight, parts = parts, layers = layers }, nil
end

return CharacterKit
