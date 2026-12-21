--!strict
-- Item definition registry (slice 2a of BB-042, see docs/ITEM-REGISTRY.md). Pure and standalone: no requires,
-- no Instances, no Roblox services, no file access. The generic DefinitionRegistry core is injected by the caller.
-- Nothing is wired: legacy ItemData stays the runtime catalog. Public definitions only (they replicate to
-- clients): no loot weights, no drop odds, no private rule data.
--
--   ItemRegistry.spec()                                  -> fresh DefinitionRegistry spec for "items"
--   ItemRegistry.validateFamilies(DefinitionRegistry, registry) -> { ok, problems }
--   ItemRegistry.build(DefinitionRegistry, lists, options?) -> (registry?, problems)
--       options.reservedIds        set of ids that must not be used (legacy ItemData ids)
--       options.knownModelSpecIds  set of asset spec ids; when absent that check is skipped
-- Bad content never throws: it is reported as problems with stable string codes.

local ItemRegistry = {}

ItemRegistry.NAME = "items"
ItemRegistry.SCHEMA_VERSION = 1
ItemRegistry.ID_PATTERN = "^[A-Z][A-Za-z0-9]*$"
ItemRegistry.PENDING_MODEL = "Pending"
ItemRegistry.MODEL_SPEC_PATTERN = "^[A-Z]+%-%d%d%d$"

ItemRegistry.FAMILIES = table.freeze({ "Weapon", "Armor", "Material", "Gem", "Potion" })
ItemRegistry.RARITIES = table.freeze({ "Common", "Uncommon", "Rare", "Epic", "Legendary" })

-- Family -> the one per-family sub-table it must carry (Material carries none).
local FAMILY_DATA: { [string]: string } = table.freeze({
	Weapon = "weapon",
	Armor = "armor",
	Gem = "gem",
	Potion = "potion",
})
local FAMILY_FIELDS: { string } = table.freeze({ "armor", "gem", "potion", "weapon" })
-- Families that are never stackable.
local GEAR: { [string]: boolean } = table.freeze({ Weapon = true, Armor = true })

type Problem = { registry: string, id: string?, field: string?, code: string, message: string }

local function problem(id: string?, field: string?, code: string, message: string): Problem
	return { registry = ItemRegistry.NAME, id = id, field = field, code = code, message = message }
end

local function isPlainTable(value: any): boolean
	return type(value) == "table" and getmetatable(value) == nil
end

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function isInteger(value: any): boolean
	return isFinite(value) and math.floor(value) == value
end

-- Same array test as DefinitionRegistry: keys exactly 1..n (an empty table counts as an empty array).
local function isArray(value: any): boolean
	if not isPlainTable(value) then
		return false
	end
	local count = 0
	for key in pairs(value) do
		if type(key) ~= "number" or not isInteger(key) or key < 1 then
			return false
		end
		count += 1
	end
	return count == #value
end

local FAMILY_SET: { [string]: boolean } = {}
for _, family in ipairs(ItemRegistry.FAMILIES) do
	FAMILY_SET[family] = true
end
table.freeze(FAMILY_SET)

-- True when a loaded definition has the shape the family rules read (guards a foreign "items" schema).
local function hasItemShape(def: any): boolean
	return type(def) == "table"
		and type(def.family) == "string"
		and FAMILY_SET[def.family] == true
		and type(def.visual) == "table"
		and type(def.visual.modelSpecId) == "string"
end

-- Fresh spec table per call, so callers cannot mutate a shared spec.
function ItemRegistry.spec(): any
	return {
		name = ItemRegistry.NAME,
		schemaVersion = ItemRegistry.SCHEMA_VERSION,
		idPattern = ItemRegistry.ID_PATTERN,
		fields = {
			displayName = { type = "string", required = true },
			description = { type = "string", required = true },
			family = { type = "enum", required = true, values = table.clone(ItemRegistry.FAMILIES) },
			rarity = { type = "enum", required = true, values = table.clone(ItemRegistry.RARITIES) },
			baseValue = { type = "integer", required = true, min = 0, doc = "ItemRules base value B" },
			tradeable = { type = "boolean", required = true },
			maxStack = { type = "integer", required = true, min = 1, max = 9999 },
			footprint = {
				type = "table",
				required = true,
				fields = {
					width = { type = "integer", required = true, min = 1, max = 4 },
					height = { type = "integer", required = true, min = 1, max = 4 },
					canRotate = { type = "boolean", required = true },
				},
			},
			visual = {
				type = "table",
				required = true,
				fields = {
					modelSpecId = { type = "string", required = true, doc = '"Pending" or an asset spec id' },
				},
			},
			weapon = {
				type = "table",
				fields = {
					weaponType = {
						type = "enum",
						required = true,
						values = { "sword", "axe", "mace", "dagger", "staff", "bow" },
					},
					damage = { type = "integer", required = true, min = 1 },
					speed = { type = "number", required = true, min = 0.1 },
				},
			},
			armor = {
				type = "table",
				fields = {
					slot = {
						type = "enum",
						required = true,
						values = { "helmet", "chest", "gloves", "boots" },
					},
					defense = { type = "integer", required = true, min = 0 },
				},
			},
			gem = {
				type = "table",
				fields = {
					element = {
						type = "enum",
						required = true,
						values = { "Fire", "Frost", "Storm", "Venom", "Holy", "Shadow" },
					},
					charges = { type = "integer", required = true, min = 1 },
				},
			},
			potion = {
				type = "table",
				fields = {
					effect = { type = "enum", required = true, values = { "Heal", "Stamina" } },
					magnitude = { type = "integer", required = true, min = 1 },
				},
			},
		},
	}
end

-- Cross-field rules the flat per-field core cannot express. Codes: missing-family-data,
-- unexpected-family-data, gear-stackable, bad-model-spec-id; plus the core's registry-not-loaded /
-- unknown-registry (passed through, never a vacuous pass on an unloaded registry).
function ItemRegistry.validateFamilies(
	DefinitionRegistry: any,
	registry: any
): { ok: boolean, problems: { Problem } }
	local problems: { Problem } = {}
	if type(registry) ~= "table" then
		table.insert(problems, problem(nil, nil, "unknown-registry", "registry is not a table"))
		return { ok = false, problems = problems }
	end
	local coreCalled, core = pcall(DefinitionRegistry.validateAll, { registry })
	if not coreCalled or type(core) ~= "table" then
		table.insert(problems, problem(nil, nil, "unknown-registry", "registry could not be validated"))
		return { ok = false, problems = problems }
	end
	if not core.ok then
		return { ok = false, problems = core.problems }
	end
	if registry.name ~= ItemRegistry.NAME or type(registry.all) ~= "function" then
		table.insert(problems, problem(nil, nil, "unknown-registry", "registry is not the items registry"))
		return { ok = false, problems = problems }
	end
	local listed, all = pcall(registry.all, registry)
	if not listed or not isArray(all) then
		table.insert(
			problems,
			problem(nil, nil, "unknown-registry", "registry:all() failed or is not an array")
		)
		return { ok = false, problems = problems }
	end
	for _, def in ipairs(all) do
		if not hasItemShape(def) then
			return {
				ok = false,
				problems = {
					problem(
						nil,
						nil,
						"unknown-registry",
						"registry named items does not carry the items schema"
					),
				},
			}
		end
	end
	for _, def in ipairs(all) do
		local id = def.id
		local own = FAMILY_DATA[def.family]
		for _, key in ipairs(FAMILY_FIELDS) do
			if key == own and def[key] == nil then
				table.insert(
					problems,
					problem(id, key, "missing-family-data", def.family .. " requires the " .. key .. " table")
				)
			elseif key ~= own and def[key] ~= nil then
				table.insert(
					problems,
					problem(
						id,
						key,
						"unexpected-family-data",
						def.family .. " must not carry a " .. key .. " table"
					)
				)
			end
		end
		if GEAR[def.family] and def.maxStack ~= 1 then
			table.insert(
				problems,
				problem(id, "maxStack", "gear-stackable", def.family .. " must have maxStack 1")
			)
		end
		local model = def.visual.modelSpecId
		if
			model ~= ItemRegistry.PENDING_MODEL
			and string.match(model, ItemRegistry.MODEL_SPEC_PATTERN) == nil
		then
			table.insert(
				problems,
				problem(
					id,
					"visual.modelSpecId",
					"bad-model-spec-id",
					'modelSpecId must be "Pending" or like GEAR-001'
				)
			)
		end
	end
	return { ok = #problems == 0, problems = problems }
end

-- Concatenates the content lists, creates and loads the registry, then runs the family rules and the
-- option-driven checks (reserved-id, unknown-model-spec-id). Returns the registry only when no problem exists.
function ItemRegistry.build(DefinitionRegistry: any, lists: any, options: any): (any, { Problem })
	local problems: { Problem } = {}
	if not isArray(lists) then
		table.insert(
			problems,
			problem(nil, "lists", "wrong-type", "lists must be a plain array of definition arrays")
		)
		return nil, problems
	end
	if options ~= nil and not isPlainTable(options) then
		table.insert(problems, problem(nil, "options", "wrong-type", "options must be a plain table"))
		return nil, problems
	end
	local reserved = if options then options.reservedIds else nil
	local known = if options then options.knownModelSpecIds else nil
	for key, set in pairs({ reservedIds = reserved, knownModelSpecIds = known }) do
		if set ~= nil and not isPlainTable(set) then
			table.insert(
				problems,
				problem(nil, "options." .. key, "wrong-type", key .. " must be a plain set")
			)
		end
	end
	local definitions = {}
	-- isArray rejects keyed tables and holes, so ipairs below never silently drops a definition.
	for index = 1, #lists do
		local list = lists[index]
		if not isArray(list) then
			table.insert(
				problems,
				problem(nil, "lists", "wrong-type", string.format("list %d is not a plain array", index))
			)
		else
			for _, def in ipairs(list) do
				table.insert(definitions, def)
			end
		end
	end
	if #problems > 0 then
		return nil, problems
	end

	local registry, specProblems = DefinitionRegistry.new(ItemRegistry.spec())
	if registry == nil then
		return nil, specProblems
	end
	local loaded, loadProblems =
		registry:load({ schemaVersion = ItemRegistry.SCHEMA_VERSION, definitions = definitions })
	if not loaded then
		return nil, loadProblems
	end

	problems = ItemRegistry.validateFamilies(DefinitionRegistry, registry).problems
	for _, def in ipairs(registry:all()) do
		if reserved ~= nil and reserved[def.id] ~= nil then
			table.insert(
				problems,
				problem(def.id, "id", "reserved-id", "id is reserved (legacy ItemData id)")
			)
		end
		local model = def.visual.modelSpecId
		if
			known ~= nil
			and model ~= ItemRegistry.PENDING_MODEL
			and string.match(model, ItemRegistry.MODEL_SPEC_PATTERN) ~= nil
			and known[model] == nil
		then
			table.insert(
				problems,
				problem(
					def.id,
					"visual.modelSpecId",
					"unknown-model-spec-id",
					"no asset spec with id " .. model
				)
			)
		end
	end
	if #problems > 0 then
		return nil, problems
	end
	return registry, problems
end

return table.freeze(ItemRegistry)
