--!strict
-- Camp definitions (issue #130; docs/CAMP-STASH-LAND-PLAN.md; BB-075): stash tiers, camp upgrades incl. furniture
-- and land plots as validated data. PURE: no requires, no Instances, no import side effects, no save write, no
-- flags. It is validated once at server start-up by EldoriaCampDefs.server.luau (warn on problems); nothing
-- consumes the definitions yet. Reuse decision: the injected DefinitionRegistry core does
-- duplicate ids, integer/NaN/range/unknown-field checks, freezing and atomic load; only the cross-rules live here.
--
--   CampDefs.content()                       -> envelope (fresh table each call)
--   CampDefs.build(DR, getItem, content?)    -> (Set?, { Problem })   never throws; nil Set = "do not activate"
--   CampDefs.describeProblems(problems)      -> { string }            one readable line per problem
--
-- ALL NUMBERS BELOW ARE PROVISIONAL until the economy pass (#20). costGold is an amount of the gold item BanditCoin
-- (display name "Gold"); it is never listed in costMaterials (a separate balance is still open, #10).
-- The workbench rows equal Settlement.UPGRADE_COSTS and are the prices the game charges. The stash tier, camp level and
-- land costs are provisional camp values that nothing charges: the hideout stages a player builds today cost
-- Hideout.COSTS, which are cheaper test values and differ on purpose.
-- Shipped content has NO paidOption; a paidOption is only legal with an earnable path and must
-- never be tradable (ADR 0018, FR-007).
export type Set = {
	stashTiers: { any },
	upgrades: { any },
	furniture: { any },
	landPlots: { any },
	byId: { [string]: any },
	registries: { [string]: any },
}

local CampDefs = {}

CampDefs.SCHEMA_VERSION = 1
CampDefs.ID_PATTERN = "^[a-z][a-z0-9_.]*$"
CampDefs.MAX_CAMP_LEVEL = 5
CampDefs.MAX_WORKBENCH_LEVEL = 3
CampDefs.MAX_GOLD = 1000000000
CampDefs.PLOT_TIERS = table.freeze({ 64, 96, 112 })
CampDefs.REGISTRY_NAMES = table.freeze({
	stashTiers = "campStashTiers",
	campUpgrades = "campUpgrades",
	furniture = "campFurniture",
	landPlots = "campLandPlots",
})

local SECTION_ORDER = { "stashTiers", "campUpgrades", "furniture", "landPlots" }
local PRODUCT_KEY_PATTERN = "^[a-z][a-z0-9_]*$"

local function costFields(fields: { [string]: any }): { [string]: any }
	fields.costGold = { type = "integer", required = true, min = 0, max = CampDefs.MAX_GOLD }
	fields.costMaterials = {
		type = "list",
		required = true,
		maxItems = 8,
		element = {
			type = "table",
			fields = {
				itemId = { type = "string", required = true },
				count = { type = "integer", required = true, min = 1, max = 1000000 },
			},
		},
	}
	return fields
end

local PAID_OPTION = {
	type = "table",
	fields = {
		productKey = { type = "string", required = true },
		tradable = { type = "boolean", required = true },
	},
}

function CampDefs.specs(): { [string]: any }
	local function spec(section: string, fields: { [string]: any }): any
		return {
			name = CampDefs.REGISTRY_NAMES[section],
			schemaVersion = CampDefs.SCHEMA_VERSION,
			idPattern = CampDefs.ID_PATTERN,
			fields = fields,
		}
	end
	return {
		stashTiers = spec(
			"stashTiers",
			costFields({
				order = { type = "integer", required = true, min = 1, max = 5 },
				gridW = { type = "integer", required = true, min = 1, max = 64 },
				gridH = { type = "integer", required = true, min = 1, max = 64 },
				tabs = { type = "integer", required = true, min = 1, max = 8 },
				source = { type = "enum", required = true, values = { "free", "earn" } },
				requiresCampLevel = {
					type = "integer",
					required = true,
					min = 1,
					max = CampDefs.MAX_CAMP_LEVEL,
				},
				paidOption = PAID_OPTION,
			})
		),
		campUpgrades = spec(
			"campUpgrades",
			costFields({
				kind = { type = "enum", required = true, values = { "campLevel", "workbench" } },
				level = { type = "integer", required = true, min = 1, max = CampDefs.MAX_CAMP_LEVEL },
				requires = {
					type = "list",
					required = true,
					maxItems = 8,
					element = { type = "string" },
				},
				grants = {
					type = "list",
					required = true,
					maxItems = 16,
					element = { type = "string" },
				},
			})
		),
		furniture = spec("furniture", {
			slotType = { type = "enum", required = true, values = { "floor", "wall", "table", "shelf" } },
			cosmeticOnly = { type = "boolean", required = true },
			assetRef = { type = "string" },
		}),
		landPlots = spec(
			"landPlots",
			costFields({
				tier = { type = "integer", required = true, min = 64, max = 112 },
				buildBudget = { type = "integer", required = true, min = 1, max = 100000 },
				requirement = { type = "string" },
				paidOption = PAID_OPTION,
			})
		),
	}
end

function CampDefs.content(): any
	local function mat(itemId: string, count: number): any
		return { itemId = itemId, count = count }
	end
	local function tier(
		order: number,
		gridW: number,
		gridH: number,
		tabs: number,
		source: string,
		gold: number,
		materials: { any },
		campLevel: number
	): any
		return {
			id = "stash.t" .. order,
			order = order,
			gridW = gridW,
			gridH = gridH,
			tabs = tabs,
			source = source,
			costGold = gold,
			costMaterials = materials,
			requiresCampLevel = campLevel,
		}
	end
	local function upgrade(
		id: string,
		kind: string,
		level: number,
		gold: number,
		materials: { any },
		requires: { string },
		grants: { string }
	): any
		return {
			id = id,
			kind = kind,
			level = level,
			costGold = gold,
			costMaterials = materials,
			requires = requires,
			grants = grants,
		}
	end
	local function furniture(id: string, slotType: string): any
		return { id = id, slotType = slotType, cosmeticOnly = true }
	end
	return {
		schemaVersion = CampDefs.SCHEMA_VERSION,
		stashTiers = {
			tier(1, 10, 15, 1, "free", 0, {}, 1),
			tier(2, 10, 24, 1, "earn", 500, { mat("Wood", 20), mat("Stone", 10) }, 2),
			tier(3, 10, 36, 1, "earn", 1500, { mat("Stone", 40), mat("IronOre", 10) }, 3),
		},
		campUpgrades = {
			upgrade(
				"camp.level.2",
				"campLevel",
				2,
				300,
				{ mat("Wood", 30) },
				{},
				{ "furniture.table_wood", "furniture.bed_straw" }
			),
			upgrade(
				"camp.level.3",
				"campLevel",
				3,
				1000,
				{ mat("Wood", 60), mat("Stone", 30) },
				{ "camp.level.2" },
				{ "furniture.banner_wall" }
			),
			upgrade(
				"camp.level.4",
				"campLevel",
				4,
				3000,
				{ mat("Stone", 80), mat("IronOre", 20) },
				{ "camp.level.3" },
				{ "furniture.shelf_oak" }
			),
			upgrade(
				"camp.level.5",
				"campLevel",
				5,
				8000,
				{ mat("IronOre", 60), mat("Herb", 30) },
				{ "camp.level.4" },
				{}
			),
			upgrade("camp.workbench.1", "workbench", 1, 0, {}, {}, {}),
			-- Workbench 2 and 3 cost exactly Settlement.UPGRADE_COSTS[1] and [2], BanditCoin as costGold (pinned by a test).
			upgrade(
				"camp.workbench.2",
				"workbench",
				2,
				3,
				{ mat("Wood", 10), mat("Stone", 5) },
				{ "camp.workbench.1", "camp.level.2" },
				{}
			),
			upgrade(
				"camp.workbench.3",
				"workbench",
				3,
				6,
				{ mat("Stone", 15), mat("Herb", 5) },
				{ "camp.workbench.2", "camp.level.3" },
				{}
			),
		},
		furniture = {
			furniture("furniture.table_wood", "table"),
			furniture("furniture.bed_straw", "floor"),
			furniture("furniture.banner_wall", "wall"),
			furniture("furniture.shelf_oak", "shelf"),
		},
		landPlots = {
			{
				id = "plot.grid.hub.1",
				tier = 96,
				buildBudget = 2000,
				costGold = 1000,
				costMaterials = { mat("Wood", 50) },
			},
		},
	}
end

local function problem(registry: string, id: string?, field: string?, code: string, message: string): any
	return { registry = registry, id = id, field = field, code = code, message = message }
end

function CampDefs.describeProblems(problems: { any }): { string }
	local lines: { string } = {}
	for _, p in ipairs(problems) do
		table.insert(
			lines,
			string.format(
				"[Eldoria] camp definitions: registry=%s code=%s id=%s field=%s message=%s",
				tostring(p.registry),
				tostring(p.code),
				tostring(p.id),
				tostring(p.field),
				tostring(p.message)
			)
		)
	end
	return lines
end

local function isEarnable(def: any): boolean
	return def.costGold > 0 or #def.costMaterials > 0
end

local function checkCost(def: any, registry: string, getItem: (string) -> any, add: (any) -> ())
	local seen: { [string]: boolean } = {}
	for index, entry in ipairs(def.costMaterials) do
		local field = string.format("costMaterials[%d]", index)
		local ok, item = pcall(getItem, entry.itemId)
		if not ok or type(item) ~= "table" then
			add(problem(registry, def.id, field, "unknown-material", entry.itemId .. " is not an item"))
		elseif item.Type ~= "Material" then
			add(problem(registry, def.id, field, "not-material", entry.itemId .. " is not a Material"))
		end
		if seen[entry.itemId] then
			add(problem(registry, def.id, field, "duplicate-material", entry.itemId .. " listed twice"))
		end
		seen[entry.itemId] = true
	end
end

local function checkPaid(def: any, registry: string, add: (any) -> ())
	local paid = def.paidOption
	if paid == nil then
		return
	end
	if paid.tradable ~= false then
		add(
			problem(
				registry,
				def.id,
				"paidOption.tradable",
				"paid-tradable",
				"a paid option must not be tradable"
			)
		)
	end
	if string.match(paid.productKey, PRODUCT_KEY_PATTERN) == nil then
		add(
			problem(
				registry,
				def.id,
				"paidOption.productKey",
				"bad-product-key",
				"productKey must match a key"
			)
		)
	end
	if not isEarnable(def) then
		add(
			problem(
				registry,
				def.id,
				"paidOption",
				"paid-without-earn-path",
				"a paid option needs a non-empty earnable cost on the same definition"
			)
		)
	end
end

local function sortedBy(list: { any }, key: string): { any }
	local copy = table.clone(list)
	table.sort(copy, function(a: any, b: any)
		return a[key] < b[key]
	end)
	return copy
end

function CampDefs.build(DR: any, getItem: any, content: any?): (Set?, { any })
	local data: any = if content == nil then CampDefs.content() else content
	if type(data) ~= "table" or getmetatable(data) ~= nil then
		return nil, { problem("campDefs", nil, nil, "wrong-type", "content must be a plain table") }
	end
	if type(getItem) ~= "function" then
		return nil, { problem("campDefs", nil, nil, "wrong-type", "getItem must be a function") }
	end

	local problems: { any } = {}
	local function add(p: any)
		table.insert(problems, p)
	end
	local sections: { [string]: boolean } = { schemaVersion = true }
	for _, section in ipairs(SECTION_ORDER) do
		sections[section] = true
	end
	for key in pairs(data) do
		if type(key) ~= "string" or not sections[key] then
			local text = if type(key) == "string" then key else "<" .. type(key) .. ">"
			add(problem("campDefs", nil, text, "unknown-field", "section is not declared"))
		end
	end

	local specs = CampDefs.specs()
	local registries: { [string]: any } = {}
	for _, section in ipairs(SECTION_ORDER) do
		local registry, specProblems = DR.new(specs[section])
		if registry == nil then
			return nil, specProblems
		end
		local ok, loadProblems = registry:load({
			schemaVersion = data.schemaVersion,
			definitions = data[section],
		})
		if not ok then
			for _, p in ipairs(loadProblems) do
				add(p)
			end
		end
		registries[section] = registry
	end
	if #problems > 0 then
		return nil, problems
	end

	local tiers = registries.stashTiers:all()
	local upgrades = registries.campUpgrades:all()
	local furniture = registries.furniture:all()
	local plots = registries.landPlots:all()

	-- Ids are unique across all four kinds (each registry already guarantees it within its own).
	local byId: { [string]: any } = {}
	local upgradeById: { [string]: any } = {}
	for _, list in ipairs({ tiers, upgrades, furniture, plots }) do
		for _, def in ipairs(list) do
			if byId[def.id] ~= nil then
				add(problem("campDefs", def.id, "id", "duplicate-id", "id is defined in more than one kind"))
			end
			byId[def.id] = def
		end
	end
	for _, def in ipairs(upgrades) do
		upgradeById[def.id] = def
	end

	-- Stash tiers.
	local tierRegistry = CampDefs.REGISTRY_NAMES.stashTiers
	local orderedTiers = sortedBy(tiers, "order")
	local previous: any = nil
	for index, tier in ipairs(orderedTiers) do
		checkCost(tier, tierRegistry, getItem, add)
		checkPaid(tier, tierRegistry, add)
		if tier.order ~= index then
			add(
				problem(
					tierRegistry,
					tier.id,
					"order",
					"tier-order-gap",
					"tier order must be contiguous from 1"
				)
			)
		end
		if tier.id ~= "stash.t" .. tier.order then
			add(problem(tierRegistry, tier.id, "id", "id-mismatch", "id must be stash.t<order>"))
		end
		if tier.source == "free" and isEarnable(tier) then
			add(problem(tierRegistry, tier.id, "source", "free-has-cost", "a free tier must cost nothing"))
		end
		if index == 1 and tier.source ~= "free" then
			add(problem(tierRegistry, tier.id, "source", "t1-not-free", "the first tier must be free"))
		end
		if tier.requiresCampLevel > 1 and upgradeById["camp.level." .. tier.requiresCampLevel] == nil then
			add(
				problem(
					tierRegistry,
					tier.id,
					"requiresCampLevel",
					"unknown-camp-level",
					"no camp.level." .. tier.requiresCampLevel .. " upgrade exists"
				)
			)
		end
		if previous ~= nil then
			if tier.gridW < previous.gridW or tier.gridH < previous.gridH or tier.tabs < previous.tabs then
				add(problem(tierRegistry, tier.id, "gridW", "tier-shrinks", "no dimension may shrink"))
			end
			if tier.gridW * tier.gridH * tier.tabs <= previous.gridW * previous.gridH * previous.tabs then
				add(problem(tierRegistry, tier.id, "tabs", "tier-not-growing", "area * tabs must grow"))
			end
		end
		previous = tier
	end

	-- Camp upgrades.
	local upgradeRegistry = CampDefs.REGISTRY_NAMES.campUpgrades
	local levels: { [string]: { number } } = { campLevel = {}, workbench = {} }
	for _, def in ipairs(upgrades) do
		checkCost(def, upgradeRegistry, getItem, add)
		local prefix = if def.kind == "campLevel" then "camp.level." else "camp.workbench."
		if def.id ~= prefix .. def.level then
			add(problem(upgradeRegistry, def.id, "id", "id-mismatch", "id must be " .. prefix .. "<level>"))
		end
		local first = if def.kind == "campLevel" then 2 else 1
		local last = if def.kind == "campLevel" then CampDefs.MAX_CAMP_LEVEL else CampDefs.MAX_WORKBENCH_LEVEL
		if def.level < first or def.level > last then
			add(problem(upgradeRegistry, def.id, "level", "level-range", "level outside the allowed range"))
		end
		table.insert(levels[def.kind], def.level)
		if def.id == "camp.workbench.1" and isEarnable(def) then
			add(
				problem(
					upgradeRegistry,
					def.id,
					"costGold",
					"workbench1-not-free",
					"workbench 1 must be free"
				)
			)
		end
		for index, ref in ipairs(def.requires) do
			if upgradeById[ref] == nil then
				add(
					problem(
						upgradeRegistry,
						def.id,
						string.format("requires[%d]", index),
						"unknown-requirement",
						ref .. " is not a camp upgrade"
					)
				)
			end
		end
		for index, ref in ipairs(def.grants) do
			if byId[ref] == nil or upgradeById[ref] ~= nil then
				add(
					problem(
						upgradeRegistry,
						def.id,
						string.format("grants[%d]", index),
						"unknown-grant",
						ref .. " is not a grantable definition"
					)
				)
			end
		end
	end
	for kind, list in pairs(levels) do
		table.sort(list)
		local expected = if kind == "campLevel" then 2 else 1
		for _, level in ipairs(list) do
			if level ~= expected then
				add(
					problem(
						upgradeRegistry,
						nil,
						"level",
						"upgrade-level-gap",
						kind .. " levels must be contiguous"
					)
				)
				break
			end
			expected += 1
		end
	end
	-- Requirement cycles (depth-first; 1 = on the current path, 2 = done).
	local state: { [string]: number } = {}
	local function visit(id: string)
		state[id] = 1
		for _, ref in ipairs(upgradeById[id].requires) do
			if upgradeById[ref] ~= nil then
				if state[ref] == 1 then
					add(
						problem(
							upgradeRegistry,
							id,
							"requires",
							"requirement-cycle",
							"requires " .. ref .. " in a cycle"
						)
					)
				elseif state[ref] == nil then
					visit(ref)
				end
			end
		end
		state[id] = 2
	end
	for _, def in ipairs(sortedBy(upgrades, "id")) do
		if state[def.id] == nil then
			visit(def.id)
		end
	end

	-- Furniture.
	local furnitureRegistry = CampDefs.REGISTRY_NAMES.furniture
	for _, def in ipairs(furniture) do
		if def.cosmeticOnly ~= true then
			add(
				problem(
					furnitureRegistry,
					def.id,
					"cosmeticOnly",
					"furniture-not-cosmetic",
					"furniture is cosmetic only"
				)
			)
		end
		if def.assetRef ~= nil and (#def.assetRef == 0 or string.find(def.assetRef, "%s") ~= nil) then
			add(
				problem(
					furnitureRegistry,
					def.id,
					"assetRef",
					"bad-asset-ref",
					"assetRef must be a catalog key"
				)
			)
		end
	end

	-- Land plots.
	local plotRegistry = CampDefs.REGISTRY_NAMES.landPlots
	for _, def in ipairs(plots) do
		checkCost(def, plotRegistry, getItem, add)
		checkPaid(def, plotRegistry, add)
		if table.find(CampDefs.PLOT_TIERS, def.tier) == nil then
			add(problem(plotRegistry, def.id, "tier", "bad-plot-tier", "tier must be 64, 96 or 112"))
		end
		if def.requirement ~= nil and upgradeById[def.requirement] == nil then
			add(
				problem(
					plotRegistry,
					def.id,
					"requirement",
					"unknown-requirement",
					def.requirement .. " is not a camp upgrade"
				)
			)
		end
	end

	if #problems > 0 then
		return nil, problems
	end
	return table.freeze({
		stashTiers = table.freeze(orderedTiers),
		upgrades = table.freeze(sortedBy(upgrades, "id")),
		furniture = table.freeze(sortedBy(furniture, "id")),
		landPlots = table.freeze(sortedBy(plots, "id")),
		byId = table.freeze(byId),
		registries = table.freeze(registries),
	}) :: any,
		{}
end

return table.freeze(CampDefs)
