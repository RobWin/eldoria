--!strict
-- Tests for src/server/CampDefs.luau (issue #130; pure, read only by the start-up check, no save write). Subject:
-- { CD, DR, getItem, Settlement, read, listAll }. The golden set runs against the real ItemData; every
-- cross-rule has one negative fixture asserting a nil set and the stable problem code.
type Case = { name: string, run: (any) -> () }

local function expect(condition: boolean, message: string)
	if not condition then
		error(message, 2)
	end
end

local function hasCode(problems: { any }, code: string): boolean
	for _, p in ipairs(problems) do
		if p.code == code then
			return true
		end
	end
	return false
end

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "CampDefs: " .. name, run = run })
end

-- Builds a mutated copy of the shipped content and asserts it is rejected with `code`.
local function rejects(s: any, label: string, code: string, mutate: (any) -> ())
	local content = s.CD.content()
	mutate(content)
	local set, problems = s.CD.build(s.DR, s.getItem, content)
	expect(set == nil, label .. ": set must be nil")
	expect(
		hasCode(problems, code),
		label .. ": expected code " .. code .. ", got " .. tostring(problems[1] and problems[1].code)
	)
end

add("golden shipped content builds against the real ItemData", function(s)
	local set, problems = s.CD.build(s.DR, s.getItem)
	expect(set ~= nil, "build failed: " .. tostring(problems[1] and problems[1].message))
	expect(#set.stashTiers == 3 and set.stashTiers[1].id == "stash.t1", "three ordered tiers")
	local sizes = { { 10, 15 }, { 10, 24 }, { 10, 36 } }
	for index, size in ipairs(sizes) do
		local tier = set.stashTiers[index]
		expect(
			tier.gridW == size[1] and tier.gridH == size[2] and tier.tabs == 1,
			"tier " .. index .. " size"
		)
	end
	expect(set.stashTiers[2].source == "earn" and set.stashTiers[3].source == "earn", "t2 and t3 are earned")
	local plot = set.byId["plot.grid.hub.1"]
	expect(plot.tier == 96 and plot.requirement == nil, "the plot is tier 96 and bought before the campfire")
	expect(set.stashTiers[1].source == "free" and set.stashTiers[1].costGold == 0, "t1 is free")
	expect(#set.upgrades == 7, "four camp levels and three workbenches")
	expect(#set.furniture == 4 and #set.landPlots == 1, "furniture and one plot")
	expect(set.byId["plot.grid.hub.1"] ~= nil, "byId lookup")
	expect(table.isfrozen(set) and table.isfrozen(set.stashTiers[1]), "frozen")
	for _, def in ipairs(set.furniture) do
		expect(def.cosmeticOnly == true, def.id .. " cosmetic")
	end
end)

add("shipped content has no paidOption and no asset id", function(s)
	local content = s.CD.content()
	for _, section in ipairs({ "stashTiers", "campUpgrades", "furniture", "landPlots" }) do
		for _, def in ipairs(content[section]) do
			expect(def.paidOption == nil, def.id .. " has a paidOption")
			expect(def.assetRef == nil, def.id .. " has an assetRef")
		end
	end
end)

add("content() returns a fresh table each call", function(s)
	local a = s.CD.content()
	a.stashTiers[1].gridW = 1
	expect(s.CD.content().stashTiers[1].gridW == 10, "fresh copy")
end)

add("workbench costs equal Settlement.UPGRADE_COSTS, gold as costGold", function(s)
	local set = s.CD.build(s.DR, s.getItem)
	expect(set ~= nil, "build")
	for level = 1, 2 do
		local def = set.byId["camp.workbench." .. (level + 1)]
		local expected = s.Settlement.UPGRADE_COSTS[level]
		expect(def.costGold > 0 and def.costGold == expected.BanditCoin, "gold of level " .. level)
		local count = 1 -- the gold
		for _, entry in ipairs(def.costMaterials) do
			expect(expected[entry.itemId] == entry.count, "amount of " .. entry.itemId)
			count += 1
		end
		local total = 0
		for _ in pairs(expected) do
			total += 1
		end
		expect(count == total, "same material set at level " .. level)
	end
	expect(
		#set.byId["camp.workbench.1"].costMaterials == 0 and set.byId["camp.workbench.1"].costGold == 0,
		"wb1 free"
	)
end)

add("rejects duplicate ids, within and across kinds", function(s)
	rejects(s, "duplicate tier id", "duplicate-id", function(c)
		table.insert(c.stashTiers, table.clone(c.stashTiers[2]))
	end)
	rejects(s, "cross-kind duplicate", "duplicate-id", function(c)
		c.furniture[1].id = "camp.level.2"
	end)
end)

add("rejects bad gold: negative, fractional, NaN, too large", function(s)
	rejects(s, "negative", "out-of-range", function(c)
		c.stashTiers[2].costGold = -1
	end)
	rejects(s, "fractional", "wrong-type", function(c)
		c.stashTiers[2].costGold = 1.5
	end)
	rejects(s, "NaN", "non-finite", function(c)
		c.stashTiers[2].costGold = 0 / 0
	end)
	rejects(s, "huge", "out-of-range", function(c)
		c.landPlots[1].costGold = 2e9
	end)
end)

add("rejects bad materials: Gold, unknown, non-material, duplicate, bad count", function(s)
	rejects(s, "Gold material", "unknown-material", function(c)
		c.stashTiers[2].costMaterials = { { itemId = "Gold", count = 5 } }
	end)
	rejects(s, "unknown", "unknown-material", function(c)
		c.landPlots[1].costMaterials = { { itemId = "NoSuchThing", count = 1 } }
	end)
	rejects(s, "not a material", "not-material", function(c)
		c.stashTiers[2].costMaterials = { { itemId = "StoneAxe", count = 1 } }
	end)
	rejects(s, "twice", "duplicate-material", function(c)
		c.stashTiers[2].costMaterials = { { itemId = "Wood", count = 1 }, { itemId = "Wood", count = 2 } }
	end)
	rejects(s, "zero count", "out-of-range", function(c)
		c.stashTiers[2].costMaterials = { { itemId = "Wood", count = 0 } }
	end)
end)

add("rejects stash tier order and growth violations", function(s)
	rejects(s, "gap", "tier-order-gap", function(c)
		table.remove(c.stashTiers, 2)
	end)
	rejects(s, "id mismatch", "id-mismatch", function(c)
		c.stashTiers[2].id = "stash.t9"
	end)
	rejects(s, "dimension shrinks", "tier-shrinks", function(c)
		c.stashTiers[3].gridW = 5
		c.stashTiers[3].tabs = 4
	end)
	rejects(s, "area*tabs flat", "tier-not-growing", function(c)
		c.stashTiers[2].gridW = 10
		c.stashTiers[2].gridH = 15
	end)
	rejects(s, "t1 not free", "t1-not-free", function(c)
		c.stashTiers[1].source = "earn"
		c.stashTiers[1].costGold = 10
	end)
	rejects(s, "free with cost", "free-has-cost", function(c)
		c.stashTiers[2].source = "free"
	end)
	rejects(s, "camp level without upgrade", "unknown-camp-level", function(c)
		c.stashTiers[3].requiresCampLevel = 5
		table.remove(c.campUpgrades, 4) -- camp.level.5, which tier t3 now requires
	end)
	rejects(s, "grid out of range", "out-of-range", function(c)
		c.stashTiers[2].gridW = 65
	end)
end)

add("rejects upgrade violations", function(s)
	rejects(s, "unknown requirement", "unknown-requirement", function(c)
		c.campUpgrades[2].requires = { "camp.level.9" }
	end)
	rejects(s, "unknown grant", "unknown-grant", function(c)
		c.campUpgrades[1].grants = { "furniture.nope" }
	end)
	rejects(s, "grant of an upgrade", "unknown-grant", function(c)
		c.campUpgrades[1].grants = { "camp.level.3" }
	end)
	rejects(s, "requirement cycle", "requirement-cycle", function(c)
		c.campUpgrades[1].requires = { "camp.level.3" }
	end)
	rejects(s, "self requirement", "requirement-cycle", function(c)
		c.campUpgrades[1].requires = { "camp.level.2" }
	end)
	rejects(s, "camp level above 5", "out-of-range", function(c)
		c.campUpgrades[4].level = 6
	end)
	rejects(s, "workbench level above 3", "level-range", function(c)
		c.campUpgrades[7].level = 4
		c.campUpgrades[7].id = "camp.workbench.4"
	end)
	rejects(s, "level gap", "upgrade-level-gap", function(c)
		table.remove(c.campUpgrades, 2)
		c.campUpgrades[2].requires = {}
	end)
	rejects(s, "workbench 1 not free", "workbench1-not-free", function(c)
		c.campUpgrades[5].costGold = 5
	end)
	rejects(s, "kind/id mismatch", "id-mismatch", function(c)
		c.campUpgrades[1].kind = "workbench"
	end)
end)

add("rejects furniture that is not purely cosmetic", function(s)
	rejects(s, "cosmeticOnly false", "furniture-not-cosmetic", function(c)
		c.furniture[1].cosmeticOnly = false
	end)
	rejects(s, "stat field", "unknown-field", function(c)
		c.furniture[1].damage = 5
	end)
	rejects(s, "armor field", "unknown-field", function(c)
		c.furniture[2].armor = 1
	end)
	rejects(s, "bad assetRef", "bad-asset-ref", function(c)
		c.furniture[1].assetRef = ""
	end)
	local content = s.CD.content()
	content.furniture[1].assetRef = "furniture_table_wood"
	local set = s.CD.build(s.DR, s.getItem, content)
	expect(set ~= nil, "a plain catalog key is accepted")
end)

add("rejects bad land plots", function(s)
	rejects(s, "tier 80", "bad-plot-tier", function(c)
		c.landPlots[1].tier = 80
	end)
	rejects(s, "unknown requirement", "unknown-requirement", function(c)
		c.landPlots[1].requirement = "camp.level.9"
	end)
	local open = s.CD.content()
	open.landPlots[1].requirement = nil
	expect(s.CD.build(s.DR, s.getItem, open) ~= nil, "a plot without requirement is accepted")
	rejects(s, "budget zero", "out-of-range", function(c)
		c.landPlots[1].buildBudget = 0
	end)
	for _, tier in ipairs({ 64, 96, 112 }) do
		local content = s.CD.content()
		content.landPlots[1].tier = tier
		expect(s.CD.build(s.DR, s.getItem, content) ~= nil, "tier " .. tier .. " is accepted")
	end
end)

add("paid options: never tradable, always with an earnable path", function(s)
	local set = (function()
		local content = s.CD.content()
		content.stashTiers[3].paidOption = { productKey = "stash_t3_pack", tradable = false }
		content.landPlots[1].paidOption = { productKey = "plot_pack", tradable = false }
		return s.CD.build(s.DR, s.getItem, content)
	end)()
	expect(set ~= nil, "a non-tradable paid option with an earn cost is accepted")
	rejects(s, "tradable", "paid-tradable", function(c)
		c.stashTiers[3].paidOption = { productKey = "stash_t3_pack", tradable = true }
	end)
	rejects(s, "paid shortcut without earn cost", "paid-without-earn-path", function(c)
		c.stashTiers[1].paidOption = { productKey = "stash_t1_pack", tradable = false }
	end)
	rejects(s, "bad key", "bad-product-key", function(c)
		c.stashTiers[3].paidOption = { productKey = "Bad Key", tradable = false }
	end)
	rejects(s, "unknown paid field", "unknown-field", function(c)
		c.stashTiers[3].paidOption = { productKey = "k", tradable = false, price = 5 }
	end)
end)

add("rejects structural problems without throwing", function(s)
	rejects(s, "unknown section", "unknown-field", function(c)
		c.flags = {}
	end)
	rejects(s, "wrong schema version", "schema-version-mismatch", function(c)
		c.schemaVersion = 2
	end)
	rejects(s, "missing section", "wrong-type", function(c)
		c.furniture = nil
	end)
	rejects(s, "bad id pattern", "bad-id", function(c)
		c.furniture[1].id = "Furniture.Table"
	end)
	rejects(s, "missing field", "missing-required", function(c)
		c.stashTiers[2].tabs = nil
	end)
	local set, problems = s.CD.build(s.DR, s.getItem, 5)
	expect(set == nil and hasCode(problems, "wrong-type"), "non-table content")
	set, problems = s.CD.build(s.DR, nil)
	expect(set == nil and hasCode(problems, "wrong-type"), "missing getItem")
	set, problems = s.CD.build(s.DR, function()
		error("boom")
	end)
	expect(
		set == nil and hasCode(problems, "unknown-material"),
		"a throwing getItem is a problem, not a throw"
	)
end)

add("describeProblems: negative gold yields readable lines, shipped content none", function(s)
	local content = s.CD.content()
	content.stashTiers[2].costGold = -5
	local set, problems = s.CD.build(s.DR, s.getItem, content)
	expect(set == nil and #problems > 0, "negative gold is rejected")
	local lines = s.CD.describeProblems(problems)
	expect(#lines == #problems, "one line per problem")
	local p = problems[1]
	local line = lines[1]
	expect(string.sub(line, 1, 26) == "[Eldoria] camp definitions", "line prefix")
	for _, part in ipairs({ p.registry, p.code, p.id, p.field, p.message }) do
		expect(string.find(line, tostring(part), 1, true) ~= nil, "line contains " .. tostring(part))
	end
	expect(string.find(line, "costGold", 1, true) ~= nil, "names the field costGold")
	local shipped, shippedProblems = s.CD.build(s.DR, s.getItem)
	expect(shipped ~= nil and #s.CD.describeProblems(shippedProblems) == 0, "shipped content yields no lines")
end)

add("source guard: CampDefs is pure and read only by the start-up script", function(s)
	local text = s.read("src/server/CampDefs.luau")
	expect(string.find(text, "require(", 1, true) == nil, "no require")
	expect(
		string.find(text, "game:", 1, true) == nil and string.find(text, "GetService", 1, true) == nil,
		"no services"
	)
	expect(string.find(text, "DataStore", 1, true) == nil, "no persistence")
	for _, path in ipairs(s.listAll("src")) do
		if path ~= "src/server/CampDefs.luau" and path ~= "src/server/EldoriaCampDefs.server.luau" then
			expect(string.find(s.read(path), "CampDefs", 1, true) == nil, path .. " mentions CampDefs")
		end
	end
	local reader = s.read("src/server/EldoriaCampDefs.server.luau")
	for _, word in ipairs({ "DataStore", "Remote", "_G", "SetAttribute", "Bindable" }) do
		expect(string.find(reader, word, 1, true) == nil, "start-up script has no " .. word)
	end
end)

return cases
