--!strict
-- Tests for src/shared/Eldoria/ItemRegistry.luau and the public item content files (slice 2a of BB-042).
-- Subject: { DR = DefinitionRegistry, IR = ItemRegistry, source = ItemRegistry source text,
--   lists = () -> fresh { weapons, armor, gems, potions } definition arrays, contentSources = { [path]: text },
--   items = legacy ItemData.Items, io = guardIo (read, listAll, decodeJson) }.
type Case = { name: string, run: (any) -> () }

local function codes(problems: { any }): string
	local out = {}
	for _, p in ipairs(problems) do
		table.insert(out, p.code .. "@" .. tostring(p.field))
	end
	return table.concat(out, ",")
end

local function expectOnly(problems: { any }, code: string, field: string?)
	assert(#problems == 1, "expected exactly one problem " .. code .. ", got " .. codes(problems))
	assert(problems[1].code == code, "expected " .. code .. ", got " .. codes(problems))
	if field ~= nil then
		assert(problems[1].field == field, "expected field " .. field .. ", got " .. codes(problems))
	end
end

-- Asserts the problems carry exactly the given code@field pairs (order-independent).
local function expectExactly(problems: { any }, expected: { string })
	local got = {}
	for _, p in ipairs(problems) do
		table.insert(got, p.code .. "@" .. tostring(p.field))
	end
	table.sort(got)
	local want = table.clone(expected)
	table.sort(want)
	assert(
		table.concat(got, ",") == table.concat(want, ","),
		"expected " .. table.concat(want, ",") .. ", got " .. table.concat(got, ",")
	)
end

-- Collects every string `id` field at any depth of a decoded JSON value (ids are nested in the specs).
local function collectIds(value: any, out: { [string]: boolean })
	if type(value) ~= "table" then
		return
	end
	if type(value.id) == "string" then
		out[value.id] = true
	end
	for _, child in pairs(value) do
		collectIds(child, out)
	end
end

-- Asset spec ids from assets/specs/*.json through the shared guard io (no fallback, no silent pass).
local function knownModelSpecIds(io: any): { [string]: boolean }
	local known: { [string]: boolean } = {}
	local files = 0
	for _, path in ipairs(io.listAll("assets/specs")) do
		if string.match(path, "%.json$") then
			files += 1
			collectIds(io.decodeJson(io.read(path)), known)
		end
	end
	assert(files > 0, "no asset spec json files found under assets/specs")
	return known
end

local function options(subject: any): any
	return { reservedIds = subject.items, knownModelSpecIds = knownModelSpecIds(subject.io) }
end

local function buildOk(subject: any, lists: any?): any
	local registry, problems = subject.IR.build(subject.DR, lists or subject.lists(), options(subject))
	assert(registry ~= nil, "build failed: " .. codes(problems))
	assert(#problems == 0, "build returned problems: " .. codes(problems))
	return registry
end

-- Finds a definition by id in fresh lists (to mutate a copy before build).
local function find(lists: any, id: string): any
	for _, list in ipairs(lists) do
		for _, def in ipairs(list) do
			if def.id == id then
				return def
			end
		end
	end
	error("fixture id not found: " .. id)
end

local function syntheticGem(id: string): any
	return {
		id = id,
		displayName = "Test Gem",
		description = "Synthetic fixture.",
		family = "Gem",
		rarity = "Uncommon",
		baseValue = 50,
		tradeable = false,
		maxStack = 5,
		footprint = { width = 1, height = 1, canRotate = false },
		visual = { modelSpecId = "Pending" },
		gem = { element = "Storm", charges = 4 },
	}
end

-- Each fixture mutates fresh valid content and must fail build with exactly one problem; codes are distinct.
local FAILING: { { code: string, field: string, mutate: (any) -> () } } = {
	{
		code = "duplicate-id",
		field = "id",
		mutate = function(lists)
			local copy = syntheticGem("CinderShard")
			table.insert(lists[3], copy)
		end,
	},
	{
		code = "unknown-enum-value",
		field = "family",
		mutate = function(lists)
			find(lists, "DawnTear").family = "Trinket"
		end,
	},
	{
		code = "out-of-range",
		field = "footprint.width",
		mutate = function(lists)
			find(lists, "RivetedHelm").footprint.width = 0
		end,
	},
	{
		code = "missing-required",
		field = "description",
		mutate = function(lists)
			find(lists, "SteadfastBrew").description = nil
		end,
	},
	{
		code = "unknown-field",
		field = "dropWeight",
		mutate = function(lists)
			find(lists, "ThornwoodDagger").dropWeight = 50
		end,
	},
	{
		code = "wrong-type",
		field = "tradeable",
		mutate = function(lists)
			find(lists, "LeatherGrips").tradeable = "yes"
		end,
	},
	{
		code = "missing-family-data",
		field = "weapon",
		mutate = function(lists)
			find(lists, "IronboundMace").weapon = nil
		end,
	},
	{
		code = "unexpected-family-data",
		field = "weapon",
		mutate = function(lists)
			find(lists, "QuiltedGambeson").weapon = { weaponType = "sword", damage = 1, speed = 1 }
		end,
	},
	{
		code = "gear-stackable",
		field = "maxStack",
		mutate = function(lists)
			find(lists, "WayfarerBoots").maxStack = 2
		end,
	},
	{
		code = "bad-model-spec-id",
		field = "visual.modelSpecId",
		mutate = function(lists)
			find(lists, "RimeStone").visual.modelSpecId = "pending"
		end,
	},
	{
		code = "reserved-id",
		field = "id",
		mutate = function(lists)
			table.insert(lists[1], syntheticGem("IronSword"))
		end,
	},
	{
		code = "unknown-model-spec-id",
		field = "visual.modelSpecId",
		mutate = function(lists)
			find(lists, "StormcallerStaff").visual.modelSpecId = "GEAR-999"
		end,
	},
}

local cases: { Case } = {
	{
		name = "itemregistry: all content builds against legacy ids and real asset spec ids",
		run = function(subject)
			local registry = buildOk(subject)
			assert(registry.name == "items" and registry.schemaVersion == 1, "name/schemaVersion")
			local result = subject.IR.validateFamilies(subject.DR, registry)
			assert(result.ok and #result.problems == 0, codes(result.problems))
			assert(#registry:all() == 18, "expected 18 items, got " .. #registry:all())
			for id in pairs(subject.items) do
				assert(not registry:has(id), "legacy id reused: " .. id)
			end
			assert(subject.items.IronSword ~= nil, "reserved set is the live ItemData catalog")
		end,
	},
	{
		name = "itemregistry: counts per family and rarity; commons outnumber legendaries",
		run = function(subject)
			local registry = buildOk(subject)
			local byFamily: { [string]: number } = {}
			local byRarity: { [string]: number } = {}
			for _, def in ipairs(registry:all()) do
				byFamily[def.family] = (byFamily[def.family] or 0) + 1
				byRarity[def.rarity] = (byRarity[def.rarity] or 0) + 1
			end
			for _, family in ipairs({ "Weapon", "Armor", "Gem", "Potion" }) do
				local n = byFamily[family] or 0
				assert(n >= 3 and n <= 6, family .. " count " .. n)
			end
			assert(byFamily.Material == nil, "no Material content in this slice")
			for _, rarity in ipairs(subject.IR.RARITIES) do
				assert((byRarity[rarity] or 0) >= 1, "rarity without item: " .. rarity)
			end
			assert(byRarity.Common > byRarity.Legendary, "commons must outnumber legendaries")
		end,
	},
	{
		name = "itemregistry: model spec ids are Pending or real; GEAR-001 is a real longsword entry",
		run = function(subject)
			local known = knownModelSpecIds(subject.io)
			assert(known["GEAR-001"], "GEAR-001 must exist in assets/specs")
			local registry = buildOk(subject)
			local pending, real = 0, 0
			for _, def in ipairs(registry:all()) do
				local model = def.visual.modelSpecId
				if model == "Pending" then
					pending += 1
				else
					real += 1
					assert(known[model], def.id .. ": unknown model spec " .. model)
				end
			end
			local sword = registry:get("HuntersLongsword")
			assert(
				sword.visual.modelSpecId == "GEAR-001" and sword.weapon.weaponType == "sword",
				"GEAR-001 sword"
			)
			assert(real >= 1 and pending > real, string.format("pending %d, real %d", pending, real))
		end,
	},
	{
		name = "itemregistry: each bad fixture fails build with its own distinct code",
		run = function(subject)
			local seen: { [string]: boolean } = {}
			for _, fixture in ipairs(FAILING) do
				local lists = subject.lists()
				fixture.mutate(lists)
				local registry, problems = subject.IR.build(subject.DR, lists, options(subject))
				assert(registry == nil, fixture.code .. " fixture must fail")
				expectOnly(problems, fixture.code, fixture.field)
				assert(not seen[fixture.code], "code reused: " .. fixture.code)
				seen[fixture.code] = true
			end
		end,
	},
	{
		name = "itemregistry: same-code variants (rarity typo, negative value, spaces, sub-table bounds)",
		run = function(subject)
			local variants: { { field: string, code: string, mutate: (any) -> () } } = {
				{
					code = "unknown-enum-value",
					field = "rarity",
					mutate = function(lists)
						find(lists, "DuskGarnet").rarity = "Legandary"
					end,
				},
				{
					code = "out-of-range",
					field = "baseValue",
					mutate = function(lists)
						find(lists, "CinderShard").baseValue = -5
					end,
				},
				{
					code = "bad-model-spec-id",
					field = "visual.modelSpecId",
					mutate = function(lists)
						find(lists, "HuntersLongsword").visual.modelSpecId = "GEAR 001"
					end,
				},
				{
					code = "out-of-range",
					field = "weapon.speed",
					mutate = function(lists)
						find(lists, "ThornwoodDagger").weapon.speed = 0.05
					end,
				},
				{
					code = "unknown-enum-value",
					field = "armor.slot",
					mutate = function(lists)
						find(lists, "RivetedHelm").armor.slot = "shield"
					end,
				},
				{
					code = "unexpected-family-data",
					field = "gem",
					mutate = function(lists)
						find(lists, "MinorMendingDraught").gem = { element = "Fire", charges = 1 }
					end,
				},
				{
					code = "out-of-range",
					field = "footprint.height",
					mutate = function(lists)
						find(lists, "AshgroveShortbow").footprint.height = 5
					end,
				},
				{
					code = "gear-stackable",
					field = "maxStack",
					mutate = function(lists)
						find(lists, "HuntersLongsword").maxStack = 5
					end,
				},
				{
					code = "unknown-field",
					field = "weapon.edge",
					mutate = function(lists)
						find(lists, "ThornwoodDagger").weapon.edge = "serrated"
					end,
				},
			}
			for _, variant in ipairs(variants) do
				local lists = subject.lists()
				variant.mutate(lists)
				local registry, problems = subject.IR.build(subject.DR, lists, options(subject))
				assert(registry == nil, variant.field .. " variant must fail")
				expectOnly(problems, variant.code, variant.field)
			end
		end,
	},
	{
		name = "itemregistry: a Weapon carrying an armor table reports foreign and missing family data",
		run = function(subject)
			-- Weapon keeps its weapon table and gains an armor table: only the foreign table is reported.
			local lists = subject.lists()
			find(lists, "IronboundMace").armor = { slot = "chest", defense = 10 }
			local registry, problems = subject.IR.build(subject.DR, lists, options(subject))
			assert(registry == nil, "weapon with armor table must fail")
			expectExactly(problems, { "unexpected-family-data@armor" })
			-- Weapon swaps its weapon table for an armor table: both codes.
			lists = subject.lists()
			local mace = find(lists, "IronboundMace")
			mace.weapon = nil
			mace.armor = { slot = "chest", defense = 10 }
			registry, problems = subject.IR.build(subject.DR, lists, options(subject))
			assert(registry == nil, "weapon with only an armor table must fail")
			expectExactly(problems, { "missing-family-data@weapon", "unexpected-family-data@armor" })
		end,
	},
	{
		name = "itemregistry: scaled bases are pre-rarity and stay in one band per family",
		run = function(subject)
			-- ItemRules scales baseValue, weapon.damage and armor.defense by instance rarity at runtime, so the
			-- definition bases must not already grow with def.rarity (no double scaling).
			local registry = buildOk(subject)
			local function band(values: { number }): (number, number)
				local lo, hi = math.huge, -math.huge
				for _, v in ipairs(values) do
					lo = math.min(lo, v)
					hi = math.max(hi, v)
				end
				return lo, hi
			end
			local valuesByFamily: { [string]: { number } } = {}
			local damage, defense = {}, {}
			for _, def in ipairs(registry:all()) do
				valuesByFamily[def.family] = valuesByFamily[def.family] or {}
				table.insert(valuesByFamily[def.family], def.baseValue)
				if def.weapon then
					table.insert(damage, def.weapon.damage)
				end
				if def.armor then
					table.insert(defense, def.armor.defense)
				end
			end
			for family, values in pairs(valuesByFamily) do
				local lo, hi = band(values)
				assert(
					lo > 0 and hi / lo <= 3,
					string.format("%s baseValue band %d..%d exceeds 3x", family, lo, hi)
				)
			end
			local dLo, dHi = band(damage)
			assert(dHi / dLo <= 2, string.format("weapon damage band %d..%d exceeds 2x", dLo, dHi))
			assert(dLo >= 5, "weapon damage below 5 collides after rounding")
			local aLo, aHi = band(defense)
			assert(aHi / aLo <= 3, string.format("armor defense band %d..%d exceeds 3x", aLo, aHi))
			assert(aLo >= 5, "armor defense below 5 collides after rounding")
			assert(#damage == 5 and #defense == 5, "expected 5 weapons and 5 armor pieces")
		end,
	},
	{
		name = "itemregistry: a synthetic extra item is a data-only addition",
		run = function(subject)
			local lists = subject.lists()
			table.insert(lists, { syntheticGem("StormglassBead") })
			local registry = buildOk(subject, lists)
			assert(
				#registry:all() == 19 and registry:get("StormglassBead").gem.element == "Storm",
				"extra item"
			)
		end,
	},
	{
		name = "itemregistry: definitions are deep-frozen copies",
		run = function(subject)
			local lists = subject.lists()
			local registry = buildOk(subject, lists)
			local def = registry:get("EmberforgedCuirass")
			assert(
				table.isfrozen(def) and table.isfrozen(def.armor) and table.isfrozen(def.footprint),
				"frozen"
			)
			assert(not rawequal(def, find(lists, "EmberforgedCuirass")), "copy, not caller table")
			local wrote = pcall(function()
				def.armor.defense = 999
			end)
			assert(not wrote and def.armor.defense == 14, "nested write must throw")
		end,
	},
	{
		name = "itemregistry: no vacuous pass on unloaded, foreign or missing registries",
		run = function(subject)
			local DR, IR = subject.DR, subject.IR
			local unloaded = DR.new(IR.spec())
			expectOnly(IR.validateFamilies(DR, unloaded).problems, "registry-not-loaded", nil)
			expectOnly(IR.validateFamilies(DR, nil).problems, "unknown-registry", nil)
			expectOnly(IR.validateFamilies(DR, { name = "items" }).problems, "unknown-registry", nil)
			local other = DR.new({ name = "other", schemaVersion = 1 })
			assert(other:load({ schemaVersion = 1, definitions = {} }), "other load")
			expectOnly(IR.validateFamilies(DR, other).problems, "unknown-registry", nil)
			-- A genuine registry named "items" with a foreign schema: reported, never thrown.
			local foreign = DR.new({ name = "items", schemaVersion = 1, fields = {} })
			assert(foreign ~= nil, "foreign spec")
			assert(foreign:load({ schemaVersion = 1, definitions = { { id = "A" } } }), "foreign load")
			local foreignCalled, foreignResult = pcall(IR.validateFamilies, DR, foreign)
			assert(
				foreignCalled,
				"validateFamilies threw on a foreign items schema: " .. tostring(foreignResult)
			)
			expectOnly(foreignResult.problems, "unknown-registry", nil)
			-- A failed atomic load stops build: only load problems, no family problems on top.
			local lists = subject.lists()
			find(lists, "IronboundMace").weapon = nil
			find(lists, "IronboundMace").rarity = "Mythic"
			local registry, problems = IR.build(DR, lists, options(subject))
			assert(registry == nil, "must fail")
			expectOnly(problems, "unknown-enum-value", "rarity")
			-- Malformed build input is reported, never thrown.
			local called, reg, bad = pcall(IR.build, DR, "x", nil)
			assert(called and reg == nil, "build threw on bad lists")
			expectOnly(bad, "wrong-type", "lists")
			called, reg, bad = pcall(IR.build, DR, { "x" }, nil)
			assert(called and reg == nil, "build threw on bad list entry")
			expectOnly(bad, "wrong-type", "lists")
			-- Keyed tables and holes are rejected, never silently dropped.
			local fresh = subject.lists()
			called, reg, bad = pcall(IR.build, DR, { weapons = fresh[1] }, nil)
			assert(called and reg == nil, "build threw on keyed lists")
			expectOnly(bad, "wrong-type", "lists")
			fresh = subject.lists()
			called, reg, bad = pcall(IR.build, DR, { fresh[1], nil, fresh[3] }, nil)
			assert(called and reg == nil, "build threw on lists with a hole")
			expectOnly(bad, "wrong-type", "lists")
			fresh = subject.lists()
			local keyedList = { extra = syntheticGem("StormglassBead") }
			for i, def in ipairs(fresh[3]) do
				keyedList[i] = def
			end
			called, reg, bad = pcall(IR.build, DR, { fresh[1], fresh[2], keyedList, fresh[4] }, nil)
			assert(called and reg == nil, "build threw on a keyed list")
			expectOnly(bad, "wrong-type", "lists")
			fresh = subject.lists()
			local holed = table.clone(fresh[4])
			holed[#holed + 2] = syntheticGem("StormglassBead")
			called, reg, bad = pcall(IR.build, DR, { fresh[1], fresh[2], fresh[3], holed }, nil)
			assert(called and reg == nil, "build threw on a list with a hole")
			expectOnly(bad, "wrong-type", "lists")
			-- Without options the reserved and asset-spec checks are skipped (the module reads no files).
			local free = subject.lists()
			table.insert(free, { syntheticGem("IronSword") })
			find(free, "StormcallerStaff").visual.modelSpecId = "GEAR-999"
			local loose = IR.build(DR, free, nil)
			assert(loose ~= nil and loose:has("IronSword"), "no options: reserved/unknown checks skipped")
		end,
	},
	{
		name = "itemregistry: module and content are pure; content carries no loot data",
		run = function(subject)
			for _, needle in ipairs({
				"require(",
				"Instance.",
				"game:",
				"DataStore",
				"SurvivorCore",
				"task.",
				"wait(",
			}) do
				assert(
					not string.find(subject.source, needle, 1, true),
					"ItemRegistry must not contain " .. needle
				)
			end
			local files = 0
			for path, text in pairs(subject.contentSources) do
				files += 1
				for _, needle in ipairs({ "require(", "dropWeight", "weight =", "Weight =", "Instance." }) do
					assert(not string.find(text, needle, 1, true), path .. " must not contain " .. needle)
				end
			end
			assert(files == 4, "expected 4 content files, got " .. files)
		end,
	},
}

return cases
