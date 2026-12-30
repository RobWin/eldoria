--!strict
-- Tests for the client-only forest: ForestScatterRules (floor, trees, every exclusion, mask, tiles) and the
-- ForestScatter controller with a fake world. Not covered: the look, real terrain, streaming and the frame rate.
-- Subject: { rules, map, landscape, start, contains, pois, read } (tests/run.luau).
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "forest scatter " .. name, run = run })
end

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

-- Rectangle 1 is the human trial wood, rectangle 2 the elf one.
local function empty(): any
	return { floor = {}, trunks = {} }
end

local function kind(
	id: string,
	realm: string,
	width: number,
	trunk: number,
	low: number,
	high: number,
	family: string?
): any
	return {
		id = id,
		realm = realm,
		family = family or "broadleaf",
		triangles = 3800,
		width = width,
		depth = width,
		height = width * 1.2,
		trunk = trunk,
		weight = 1,
		scaleMin = low,
		scaleMax = high,
	}
end

local TREES = {
	humans = {
		kind("Baum_1", "humans", 34, 3, 0.8, 1.2),
		kind("Baum_2", "humans", 24, 2, 0.8, 1.2),
		kind("Baum_6", "humans", 20, 2, 0.8, 1.2, "conifer"),
	},
	elves = { kind("Baum_3", "elves", 76, 7, 0.6, 1.15) },
	dwarves = { kind("Baum_4", "dwarves", 22, 2, 0.8, 1.2, "conifer") },
	orcs = { kind("Baum_5", "orcs", 20, 2, 0.8, 1.2, "burnt") },
}

-- One baked rectangle on the real map data.
local function realField(rules: any, rect: any, mask: any?, change: any?): any
	local options: any = { rects = { rect }, trees = TREES }
	for key, value in change or {} do
		options[key] = value
	end
	return rules.field({ [rect.id] = mask or empty() }, options)
end

-- The human rectangle as one closed wood without anything in it.
local function openField(rules: any, change: any?, mask: any?): any
	local options: any = { roads = {}, places = {}, threshold = -10 }
	for key, value in change or {} do
		options[key] = value
	end
	return realField(rules, rules.RECTS[1], mask, options)
end

local function eachItem(rules: any, field: any, visit: (any) -> ())
	for _, rect in field.rects do
		for ix = rect.x0 / rules.CELL, rect.x1 / rules.CELL - 1 do
			for iz = rect.z0 / rules.CELL, rect.z1 / rules.CELL - 1 do
				for _, item in rules.plan(field, ix, iz) do
					visit(item)
				end
			end
		end
	end
end

local function allTrees(rules: any, field: any): { any }
	local list = {}
	local size = rules.TREES.CELL
	for _, rect in field.rects do
		for ix = rect.x0 / size, rect.x1 / size - 1 do
			for iz = rect.z0 / size, rect.z1 / size - 1 do
				for _, tree in rules.trees(field, ix, iz) do
					table.insert(list, tree)
				end
			end
		end
	end
	return list
end

local function rectOf(rules: any, id: string): any
	for _, rect in rules.RECTS do
		if rect.id == id then
			return rect
		end
	end
	error("no rectangle " .. id)
end

-- ---------------------------------------------------------------------------------------------- data

add("rectangles fit the grids, start with the trial and cover the map", function(s)
	local rules = s.rules
	expect(rules.RECTS[1].id == "human" and rules.RECTS[2].id == "elf", "trial first")
	expect(table.concat(rules.TRIAL, ",") == "human,elf", "trial")
	local area, ids = 0, {}
	for i, rect in rules.RECTS do
		expect(not ids[rect.id], "id twice")
		ids[rect.id] = true
		for _, at in { rect.x0, rect.z0, rect.x1, rect.z1 } do
			expect(at % 64 == 0 and math.abs(at) <= 8000, rect.id .. " off the grid")
		end
		area += if i > 2 then (rect.x1 - rect.x0) * (rect.z1 - rect.z0) else 0
	end
	expect(area == 16000 * 16000, "tiles cover the map")
	for i, region in { "humans", "elves" } do
		local rect = rules.RECTS[i]
		for _, x in { rect.x0, rect.x1 } do
			for _, z in { rect.z0, rect.z1 } do
				expect(s.contains(region, x, z), rect.id .. " corner outside " .. region)
			end
		end
	end
end)

add("species are current catalog uploads and no trees", function(s)
	local count = 0
	for name, spec in s.rules.SPECIES do
		count += 1
		local text = s.read("assets/catalog/models/" .. spec.source .. ".json")
		local after = string.match(text, '"id": "' .. spec.assetId .. '",%s*"state": "(%a+)"')
		expect(after == "current", name .. " id is not current")
		for _, tree in { "oak", "birch", "sapling", "silverleaf", "blossom", "maple", "%-tree", "spruce" } do
			expect(not string.find(spec.source, tree), name .. " is a tree")
		end
	end
	expect(count == 28, "28 species")
	for realm, spec in s.rules.REALMS do
		for _, mix in { spec.mix, spec.carpet or {} } do
			for _, row in mix do
				expect(s.rules.SPECIES[row[1]] ~= nil, "unknown species " .. row[1] .. " in " .. realm)
			end
		end
	end
	local elf = s.rules.speciesOf({ s.rules.RECTS[2] })
	expect(elf.bluebell and elf.silverLog and not elf.ashFern and not elf.berry, "species of one realm")
end)

add("toy species: uniform scale, white unless they name a colour", function(s)
	local toys, old = 0, {}
	for name, spec in s.rules.SPECIES do
		local r, g, b = s.rules.colorOf(name)
		if string.sub(spec.source, 1, 8) == "env-toy-" then
			toys += 1
			local text = s.read("assets/specs/" .. spec.source .. ".json")
			local x, z, y = string.match(text, '"dimensions": %[%s*([%d%.]+),%s*([%d%.]+),%s*([%d%.]+)')
			for i, value in { x, y, z } do
				expect(
					math.abs(spec.size[i] - (tonumber(value) :: number) * spec.scale) < 0.01,
					name .. " size " .. i
				)
			end
			local modules = 0
			for count in string.gmatch(text, '"triangles": (%d+)') do
				modules += tonumber(count) :: number
			end
			expect(spec.triangles == modules, name .. " triangles")
			local white = r == 255 and g == 255 and b == 255
			expect(white == (name ~= "ashScrub"), name .. " colour")
		else
			table.insert(old, name)
			expect(r == nil and spec.scale == nil and spec.color == nil, name .. " keeps its look")
		end
	end
	table.sort(old)
	local kept = "ashFern ashLog charredRoot cinderLitter frostLog log mushroom root silverLog stoneCap"
	expect(toys == 18 and table.concat(old, " ") == kept, "species without an approved toy upload")
end)

add("the generated map data follows vr_landscape", function(s)
	local roads, regions = s.landscape("ROADS"), s.landscape("REGIONS")
	expect(#roads == #s.map.roads, "roads")
	for i, road in roads do
		expect(road == s.map.roads[i], "road " .. i)
	end
	for realm, spec in regions do
		local data = s.map.realms[realm]
		expect(data.woodSeed == spec.seed and data.threshold == spec.threshold, "wood of " .. realm)
		expect(s.rules.REALMS[realm] ~= nil, "no mix for " .. realm)
		expect(table.find(data.ground, spec.floor), "floor of " .. realm)
		for _, material in { spec.path, table.unpack(spec.roadMaterials) } do
			expect(not table.find(data.ground, material), material .. " is a road in " .. realm)
		end
	end
end)

add("every place of the map is in the data and in its realm", function(s)
	local byId = {}
	for _, row in s.map.places do
		byId[row[1]] = row
		expect(s.contains(row[3], row[4], row[5]), row[1] .. " realm")
		expect(row[6] >= 40, row[1] .. " radius")
	end
	for _, poi in s.pois do
		local row = byId[poi.id]
		expect(row ~= nil and row[4] == poi.x and row[5] == poi.z and row[6] >= poi.radius, poi.id)
	end
end)

add("the enemy reach is the area of the enemy brain, as vr_landscape reads it", function(s)
	local source, E = s.read("tools/studio/vr_landscape.luau"), s.rules.ENEMY
	expect(string.find(source, "add(marker, " .. E.camp .. ")", 1, true), "camp")
	expect(string.find(source, "add(marker, " .. E.guard .. ")", 1, true), "guard")
	expect(string.find(source, "exclusion = campReach(marker, spawnRadius)", 1, true), "exclusion")
	expect(string.find(source, "rules.enemyReach(rules.areaOf(own, leash, farthest))", 1, true), "rules")
	-- The numbers of the rules are those of the runtime.
	local plan, brain = s.read("src/server/RealmPlan.luau"), s.read("src/server/EnemyBrain.luau")
	expect(string.find(plan, "RealmPlan.GUARD_RADIUS = " .. E.area .. "\n", 1, true), "default area")
	expect(string.find(plan, "RealmPlan.GUARD_RADIUS_MIN = " .. E.guardMin .. "\n", 1, true), "guard min")
	expect(string.find(plan, "RealmPlan.GUARD_RADIUS_MAX = " .. E.areaMax .. "\n", 1, true), "area max")
	expect(string.find(plan, "RealmPlan.LEASH_RADIUS_MIN = " .. E.areaMin .. " ", 1, true), "leash min")
	expect(
		string.find(
			plan,
			"then math.clamp(leash, RealmPlan.LEASH_RADIUS_MIN, RealmPlan.GUARD_RADIUS_MAX)",
			1,
			true
		),
		"leash"
	)
	expect(string.find(plan, "return if farthest > radius then farthest + 5 else radius", 1, true), "grows")
	expect(string.find(plan, "LeashRange = 500", 1, true), "limit")
	expect(string.find(brain, "EnemyBrain.PROVOKED_FACTOR = " .. E.provoked .. "\n", 1, true), "provoked")
	expect(string.find(brain, "EnemyBrain.EDGE_FACTOR = " .. E.edge .. " ", 1, true), "edge")
	-- Where it is enforced: the distance from the post (the camp marker) in the plane, with and without the factors.
	expect(
		string.find(
			brain,
			"local centre = agent.anchor\n\t\tlocal away = distance(centre, agent.position)",
			1,
			true
		),
		"anchor"
	)
	expect(string.find(brain, "and away < limit * EnemyBrain.EDGE_FACTOR", 1, true), "edge check")
	expect(
		string.find(s.read("src/server/EnemyGeometry.luau"), "(a.x - b.x) ^ 2 + (a.z - b.z) ^ 2", 1, true),
		"2D"
	)
	expect(string.find(s.read("src/server/RealmEnemies.luau"), "radius = camp.radius,", 1, true), "post")
	-- Nothing else holds an enemy: the vendor leashRange is only copied, never read, by Mobs and the enemy mind.
	for _, path in
		{
			"src/shared/SurvivorCore/systems/Mobs.luau",
			"src/server/EnemyBrain.luau",
			"src/server/EnemyHost.luau",
			"src/server/EnemyTactics.luau",
		}
	do
		local code = string.gsub(s.read(path), "\n[^\n]*[lL]eashRange = [^\n]*", "") -- the two lines that resolve and copy it
		expect(string.find(code, "eashRange") == nil, path .. " reads leashRange")
	end
	-- areaOf mirrors RealmPlan.areaRadius: GuardRadius, else a valid LeashRange, else 90; the last two grow to the spawn.
	local area = s.rules.areaOf
	expect(area(nil, nil, 32) == 90 and area(nil, nil, 80) == 90 and area(nil, nil, 100) == 105, "default")
	expect(area(60, 30, 80) == 60 and area(10, nil, 0) == 25 and area(999, nil, 0) == 250, "GuardRadius")
	expect(area(0 / 0, nil, 32) == 90, "no number")
	expect(area(nil, 60, 32) == 60 and area(nil, 60, 80) == 85 and area(nil, 5, 0) == 10, "LeashRange")
	expect(area(nil, 400, 0) == 250 and area(nil, 60.5, 0) == 90 and area(nil, 501, 0) == 90, "limits")
	expect(area(nil, 0, 0) == 90 and area(nil, "60", 0) == 90, "refused")
	expect(s.rules.enemyReach(90) == 184 and s.rules.enemyReach(25) == 57, "reach")
	expect(s.rules.enemyReach(250) == 496 and s.rules.enemyReach(105) == 213, "reach")
	expect(
		s.rules.markerRadius("EnemyCamp", nil, "x") == 20 and s.rules.markerRadius("EnemyCamp", 70, nil) == 70,
		"camps"
	)
end)

-- ---------------------------------------------------------------------------------------------- floor

add("plans are repeatable, dense and capped", function(s)
	for i, name in { "human", "elf" } do
		local rect = s.rules.RECTS[i]
		local field, again = realField(s.rules, rect), realField(s.rules, rect)
		local total, planted, bluebells = 0, 0, 0
		for ix = rect.x0 / 32, rect.x1 / 32 - 1 do
			for iz = rect.z0 / 32, rect.z1 / 32 - 1 do
				local a, b = s.rules.plan(field, ix, iz), s.rules.plan(again, ix, iz)
				expect(#a == #b and #a <= s.rules.MAX_PER_CELL, "count")
				for k, item in a do
					expect(item.x == b[k].x and item.yaw == b[k].yaw and item.id == b[k].id, "repeatable")
					expect(item.x // 32 == ix and item.z // 32 == iz, "inside its cell")
					bluebells += if item.id == "bluebell" then 1 else 0
				end
				total += #a
				planted += if #a > 0 then 1 else 0
			end
		end
		expect(planted > 300 and total / planted > 8, name .. " is too thin")
		expect((bluebells > 1000) == (name == "elf"), name .. " bluebells " .. bluebells)
		expect(#s.rules.plan(field, rect.x0 / 32 - 1, rect.z0 / 32) == 0, "outside")
	end
end)

add("roads stay free with the whole plant", function(s)
	for i = 1, 2 do
		local field = realField(s.rules, s.rules.RECTS[i])
		eachItem(s.rules, field, function(item)
			expect(s.rules.roadDistance(field, item.x, item.z) >= item.radius, "on a road")
		end)
	end
	local beside = 0
	eachItem(s.rules, openField(s.rules, { roads = { "20:-2560,7000,-1536,7000" } }), function(item)
		expect(math.abs(item.z - 7000) >= 10 + item.radius, "on the test road")
		beside += if math.abs(item.z - 7000) < 40 then 1 else 0
	end)
	expect(beside > 50, "but plants grow beside it")
end)

add("starts, exits, camps and places stay free", function(s)
	for tag, radius in s.rules.MARKERS do
		expect(radius >= 14, "radius of " .. tag)
	end
	for _, name in { "start", "exit", "camp", "surprise", "burnt" } do
		local r = 60
		local field = openField(s.rules, { places = { { "x", name, "humans", -2000, 7200, r } :: { any } } })
		eachItem(s.rules, field, function(item)
			expect(
				(item.x + 2000) ^ 2 + (item.z - 7200) ^ 2 >= (r + item.radius) ^ 2 - 1e-6,
				"inside " .. name
			)
		end)
	end
	for i = 1, 2 do
		local seen = 0
		eachItem(s.rules, realField(s.rules, s.rules.RECTS[i]), function(item)
			for _, row in s.map.places do
				if row[2] == "camp" or row[2] == "start" then
					local d = math.sqrt((item.x - row[4]) ^ 2 + (item.z - row[5]) ^ 2)
					expect(d >= row[6] + item.radius - 1e-6, "too close to " .. row[1])
					seen += if d < 150 then 1 else 0
				end
			end
		end)
		expect(seen > 50, "undergrowth near the camps")
	end
end)

add("baked buildings stay free with the whole plant", function(s)
	local rect = s.rules.RECTS[1]
	local x0, z0 = rect.x0 + 50 * 8, rect.z0 + 40 * 8
	local text = s.rules.encodeMask(rect, function(ix: number, iz: number)
		return ix >= 50 and ix < 56 and iz >= 40 and iz < 45
	end)
	local field = openField(s.rules, nil, s.rules.decodeMask(rect, text))
	local function gap(item: any): number
		local dx = math.max(x0 - item.x, 0, item.x - (x0 + 48))
		local dz = math.max(z0 - item.z, 0, item.z - (z0 + 40))
		return math.max(dx, dz)
	end
	local around = 0
	eachItem(s.rules, field, function(item)
		expect(gap(item) >= item.radius - 1e-6, "in the building")
		around += if gap(item) < 30 then 1 else 0
	end)
	expect(around > 20, "plants around it")
	for _, tree in allTrees(s.rules, field) do
		expect(gap(tree) >= 0.6 * tree.radius - 1e-6, "crown in the building")
	end
end)

add("mask survives the round trip and refuses foreign text", function(s)
	local rules = s.rules
	for _, rect in { rules.RECTS[2], rules.RECTS[3] } do
		local columns = (rect.x1 - rect.x0) / 8
		local function pattern(ix: number, iz: number): boolean
			return (ix * 7 + iz * 13) % 5 == 0 or iz > 90
		end
		local function trunk(ix: number, iz: number): boolean
			return (ix * 11 + iz * 5) % 23 == 0
		end
		local function high(ix: number, iz: number): boolean
			return ix > 20 and ix % 9 < 4 and iz % 7 < 3
		end
		local mask = rules.decodeMask(rect, rules.encodeMask(rect, pattern, trunk, high))
		for ix = 0, columns - 1 do
			for iz = 0, columns - 1 do
				local at = iz * columns + ix
				expect((mask.floor[at] == true) == pattern(ix, iz), "field " .. ix .. "," .. iz)
				expect((mask.trunks[at] == true) == trunk(ix, iz), "trunk " .. ix .. "," .. iz)
				expect((mask.high[at] == true) == high(ix, iz), "high " .. ix .. "," .. iz)
			end
		end
	end
	local rect = rules.RECTS[2]
	local text = rules.encodeMask(rect, function(ix: number)
		return ix % 9 == 0
	end, function(ix: number, iz: number)
		return ix == 5 and iz % 7 == 0
	end)
	expect(rules.decodeMask(rect, text) ~= nil, "good text")
	for _, bad in { "", string.sub(text, 2), string.sub(text, 1, -2), "!" .. text, text .. "1", 5 :: any } do
		expect(rules.decodeMask(rect, bad) == nil, "accepted a bad mask")
	end
	expect(rules.decodeMask(rect, nil) == nil, "accepted a missing mask")
	expect(rules.decodeMask(rules.RECTS[3], text) == nil, "accepted the mask of a smaller rectangle")
	expect(rules.maskKey(rect) ~= rules.maskKey(rules.RECTS[1]), "keys differ")
	expect(#rules.encodeMask(rect, function()
		return false
	end) < 18, "an empty tile costs nothing")
	local zones = rules.decodeZones(rules.encodeZones({ { x = -12.4, z = 7, r = 139.2 } }))
	expect(#zones == 1 and zones[1].x == -12 and zones[1].r == 140, "zones")
	expect(#rules.decodeZones("") == 0 and rules.decodeZones("1,2") == nil, "zone text")
end)

add("only flat forest ground of the realm carries plants", function(s)
	local allowed = s.rules.groundAllowed
	expect(allowed("LeafyGrass", 1, "humans") and allowed("Grass", 0.9, "elves"), "forest floor")
	expect(allowed("Ground", 1, "dwarves") and allowed("Basalt", 1, "orcs"), "floor of the other realms")
	expect(not allowed("Ground", 1, "humans") and not allowed("Mud", 1, "dwarves"), "roads of the realm")
	for realm in s.rules.REALMS do
		expect(not allowed("Grass", math.cos(math.rad(31)), realm), "steep slope")
		for _, material in { "Water", "Cobblestone", "Sand", "Rock", "CrackedLava" } do
			expect(not allowed(material, 1, realm), material)
		end
	end
end)

add("cells come nearest first, only within the radius and only on baked ground", function(s)
	local field = realField(s.rules, s.rules.RECTS[1])
	local list = s.rules.cellsNear(field, 32, -2048, 7296, 150)
	expect(#list > 50 and #list < 90, "count " .. #list)
	for i, near in list do
		expect(near.distance <= 150 and near.x == near.ix * 32 + 16, "near")
		expect(i == 1 or near.distance >= list[i - 1].distance, "order")
	end
	expect(#s.rules.cellsNear(field, 32, 3000, 3000, 150) == 0, "nothing elsewhere")
	expect(#s.rules.cellsNear(field, 32, -2560, 7296, 150) < #list * 0.6, "half at the border")
end)

-- ---------------------------------------------------------------------------------------------- trees

add("trees keep their distance across cells and are dense", function(s)
	for i = 1, 2 do
		local field = realField(s.rules, s.rules.RECTS[i])
		local list = allTrees(s.rules, field)
		expect(#list > 500, "trees " .. #list)
		for a, tree in list do
			for b = a + 1, #list do
				local other = list[b]
				local need = s.rules.TREE_GAP_MIN
				expect((tree.x - other.x) ^ 2 + (tree.z - other.z) ^ 2 >= need * need, "trunks too close")
			end
		end
	end
	local dense = #allTrees(s.rules, openField(s.rules))
	expect(dense / (1024 * 1024 / 10000) > 14, "closed wood " .. dense)
end)

add("the order of asking does not change the trees", function(s)
	local rect = s.rules.RECTS[2]
	local forward, backward = realField(s.rules, rect), realField(s.rules, rect)
	for ix = rect.x1 / 64 - 1, rect.x0 / 64, -1 do
		for iz = rect.z1 / 64 - 1, rect.z0 / 64, -1 do
			local calls = 0
			while not s.rules.prepareTrees(backward, ix, iz) do
				calls += 1
				expect(calls < 40, "never ready")
			end
		end
	end
	local a, b = allTrees(s.rules, forward), allTrees(s.rules, backward)
	expect(#a == #b, "count")
	for i, tree in a do
		expect(tree.x == b[i].x and tree.z == b[i].z and tree.scale == b[i].scale, "tree " .. i)
	end
end)

add("adjacent tiles have no seam and no fade between them", function(s)
	local rules = s.rules
	local west, east = rectOf(rules, "t_3_9"), rectOf(rules, "t_4_9")
	local whole = { id = "whole", x0 = west.x0, z0 = west.z0, x1 = east.x1, z1 = east.z1 }
	local options = { trees = TREES, roads = {}, places = {}, threshold = -10 }
	local function with(rects: { any }): any
		local masks, all = {}, table.clone(options) :: any
		for _, rect in rects do
			masks[rect.id] = empty()
		end
		all.rects = rects
		return rules.field(masks, all)
	end
	local split, joined, alone = with({ west, east }), with({ whole }), with({ west })
	local border, z0 = west.x1, west.z0 + 320
	local function strip(field: any, from: number, to: number): (number, number, string)
		local trees, plants, text = 0, 0, {}
		for x = from, to - 1, 64 do
			for z = z0, z0 + 639, 64 do
				for _, tree in rules.trees(field, x / 64, z / 64) do
					trees += 1
					table.insert(text, tree.x .. "," .. tree.z)
				end
			end
		end
		for x = from, to - 1, 32 do
			for z = z0, z0 + 639, 32 do
				for _, item in rules.plan(field, x / 32, z / 32) do
					plants += 1
					table.insert(text, item.id .. item.x .. "," .. item.z)
				end
			end
		end
		return trees, plants, table.concat(text, " ")
	end
	local trees, plants, text = strip(split, border - 64, border + 64)
	local _, _, same = strip(joined, border - 64, border + 64)
	expect(text == same, "two tiles differ from one")
	local innerTrees, innerPlants = strip(split, border - 384, border - 256)
	expect(trees > innerTrees * 0.8 and plants > innerPlants * 0.85, "thin at the border")
	local fadedTrees, fadedPlants = strip(alone, border - 64, border)
	expect(fadedTrees < trees * 0.35 and fadedPlants < plants * 0.35, "an open edge thins out")
end)

add("trees stay out of the reach of every camp", function(s)
	for i = 1, 2 do
		local near = 0
		for _, tree in allTrees(s.rules, realField(s.rules, s.rules.RECTS[i])) do
			for _, row in s.map.places do
				local d = math.sqrt((tree.x - row[4]) ^ 2 + (tree.z - row[5]) ^ 2)
				if row[2] == "camp" then
					expect(d >= 140 + tree.trunk / 2, "enemies of " .. row[1])
					near += if d < 260 then 1 else 0
				elseif row[2] == "start" then
					expect(d >= 40, "on " .. row[1])
				end
			end
		end
		expect(near > 20, "forest right behind it")
	end
	local field = openField(s.rules, { zones = { { x = -2048, z = 7296, r = 188 } } })
	for _, tree in allTrees(s.rules, field) do
		expect((tree.x + 2048) ^ 2 + (tree.z - 7296) ^ 2 >= 188 ^ 2, "baked guard camp")
	end
	expect(#s.rules.plan(field, -2048 / 32, 7296 / 32) > 0, "undergrowth stays")
end)

add("trees leave roads and saved trunks free", function(s)
	local rules, rect = s.rules, s.rules.RECTS[1]
	local field = openField(rules, { roads = { "20:-2560,7000,-1536,7000" } })
	for _, tree in allTrees(rules, field) do
		expect(math.abs(tree.z - 7000) >= 13 + tree.trunk / 2, "on the road")
	end
	-- A saved tree every 48 studs, also in the cells next to each other.
	local text = rules.encodeMask(rect, function()
		return false
	end, function(ix: number, iz: number)
		return ix % 6 == 0 and iz % 6 == 0
	end)
	local mask = rules.decodeMask(rect, text)
	local list = allTrees(rules, openField(rules, nil, mask))
	expect(#list > 200, "still room between them")
	for _, tree in list do
		local dx = (tree.x - rect.x0) % 48
		local dz = (tree.z - rect.z0) % 48
		local nx = if dx > 28 then dx - 48 else dx
		local nz = if dz > 28 then dz - 48 else dz
		-- Distance to the nearest point of the field that holds the trunk.
		local gx, gz = math.max(-nx, 0, nx - 8), math.max(-nz, 0, nz - 8)
		expect(gx * gx + gz * gz >= rules.TREE_GAP_MIN ^ 2 - 1e-6, "at a saved trunk")
	end
end)

add("elf settlements lie in the wood, others stay open", function(s)
	local rules = s.rules
	local function around(realm: string): number
		local count = 0
		local field = openField(
			rules,
			{ places = { { "v", "village", realm, -2048, 7296, 200 } :: { any } }, threshold = 10 }
		)
		local open = openField(rules, { places = { { "v", "village", realm, -2048, 7296, 200 } :: { any } } })
		for _, tree in allTrees(rules, if realm == "elves" then field else open) do
			local d = math.sqrt((tree.x + 2048) ^ 2 + (tree.z - 7296) ^ 2)
			expect(d > 70, "on the square")
			count += if d < 200 then 1 else 0
		end
		return count
	end
	expect(around("elves") > 80, "elf houses without a wood")
	expect(around("humans") == 0, "trees in a human village")
end)

add("every forest area has one tree family, the same on every client", function(s)
	local rules = s.rules
	local change, conifer, total = 0, 0, 0
	for x = -2000, 1000, 50 do
		for z = -3000, 7000, 50 do
			if not s.contains("humans", x, z) then
				continue
			end
			total += 1
			local family = rules.familyAt("humans", x, z)
			conifer += if family == "conifer" then 1 else 0
			change += if rules.familyAt("humans", x + 50, z) ~= family then 1 else 0
		end
	end
	expect(conifer / total > 0.2 and conifer / total < 0.55, "conifer share " .. conifer / total)
	expect(change / total < 0.08, "areas are too small " .. change / total)
	for _, row in { { "elves", "broadleaf" }, { "dwarves", "conifer" }, { "orcs", "burnt" } } do
		for x = -7000, 7000, 700 do
			expect(rules.familyAt(row[1], x, 0) == row[2], row[1])
		end
	end
	local rect = rectOf(rules, "t_4_3")
	local seen = {}
	for _, tree in allTrees(rules, realField(rules, rect, nil, { roads = {}, places = {}, threshold = -10 })) do
		if tree.realm == "humans" then
			local family = if tree.id == "Baum_6" then "conifer" else "broadleaf"
			expect(rules.familyAt("humans", tree.x, tree.z) == family, "mixed area")
			seen[family] = true
		end
	end
	expect(next(seen) ~= nil, "no trees")
	-- Without conifers the whole realm is broadleaf.
	local only = { humans = { TREES.humans[1] } }
	expect(#allTrees(rules, openField(rules, { trees = only })) > 500, "missing family")
	expect(
		rules.familyOf("env-veg-spruce-large") == "conifer" and rules.familyOf("env-veg-oak-a") == "broadleaf",
		"names"
	)
	expect(
		rules.familyOf("env-veg-scorched-oak") == "burnt" and rules.familyOf("env-greenvale-rock-d") == nil,
		"names"
	)
end)

add("crowns are green with slight variation", function(s)
	local low, high = 255, 0
	for i = 0, 400 do
		local r, g, b = s.rules.leafColor(i * 211 % 7000 - 3500, i * 97 % 9000, i % 11 / 10)
		expect(g > r + 20 and r > b, "not green: " .. r .. "," .. g .. "," .. b)
		low, high = math.min(low, g), math.max(high, g)
	end
	expect(high - low > 10 and high - low < 50, "variation " .. low .. " to " .. high)
end)

add("the elf forest has giants with their distance, only there", function(s)
	local rules = s.rules
	local function giantsOf(field: any): { any }
		local list = {}
		for _, rect in field.rects do
			for ix = rect.x0 // 128, (rect.x1 - 1) // 128 do
				for iz = rect.z0 // 128, (rect.z1 - 1) // 128 do
					for _, giant in rules.giants(field, ix, iz) do
						table.insert(list, giant)
					end
				end
			end
		end
		return list
	end
	local rect = rules.RECTS[2]
	local field = realField(rules, rect, nil, { roads = {}, places = {}, threshold = -10 })
	local list = giantsOf(field)
	expect(#list > 150, "giants " .. #list)
	for a, giant in list do
		local height = 76 * 1.2 * giant.scale
		expect(height >= rules.GIANT_LOWEST and height <= 130 and giant.radius <= 50, "height " .. height)
		for b = a + 1, #list do
			local other = list[b]
			expect((giant.x - other.x) ^ 2 + (giant.z - other.z) ^ 2 >= 45 * 45, "too close")
		end
	end
	for _, tree in allTrees(rules, field) do
		expect(tree.scale * 76 * 1.2 >= 45 - 1e-6, "a low tree in the elf forest")
		for _, giant in list do
			expect((giant.x - tree.x) ^ 2 + (giant.z - tree.z) ^ 2 >= 18 * 18, "tree in a giant")
		end
	end
	expect(#giantsOf(openField(rules)) == 0, "giants of the humans")
	-- The order of asking does not matter, and a layer plans one giant cell per call.
	local again = realField(rules, rect, nil, { roads = {}, places = {}, threshold = -10 })
	local layer = rules.giantLayer(again)
	for ix = rect.x1 / 128 - 1, rect.x0 / 128, -1 do
		for iz = rect.z1 // 128, rect.z0 // 128, -1 do
			local calls, before = 0, again.giantCount
			while layer.plan(ix, iz) == nil do
				calls += 1
				expect(again.giantCount - before <= 1 and calls < 40, "one cell per call")
				before = again.giantCount
			end
		end
	end
	local other = giantsOf(again)
	expect(#other == #list, "count")
	for i, giant in list do
		expect(giant.x == other[i].x and giant.scale == other[i].scale, "giant " .. i)
	end
end)

add("the wood closes around the elf sites but stays out of decks and guard zones", function(s)
	local rules, rect = s.rules, s.rules.RECTS[2]
	local cx, cz = -7040, -1152
	-- A deck of 64 x 64 studs high up in the middle of the site; the floor below it is free.
	local text = rules.encodeMask(
		rect,
		function()
			return false
		end,
		nil,
		function(ix: number, iz: number)
			return math.abs(ix - 63.5) < 4 and math.abs(iz - 63.5) < 4
		end
	)
	local change = {
		roads = {},
		places = {},
		threshold = 10,
		sites = { { x = cx, z = cz, r = 60 } },
		zones = { { x = cx + 150, z = cz, r = 68 } },
	}
	local field = realField(rules, rect, rules.decodeMask(rect, text), change)
	local all, near = allTrees(rules, field), 0
	for ix = rect.x0 // 128, (rect.x1 - 1) // 128 do
		for iz = rect.z0 // 128, (rect.z1 - 1) // 128 do
			for _, giant in rules.giants(field, ix, iz) do
				table.insert(all, giant)
			end
		end
	end
	for _, tree in all do
		local gap = math.max(math.abs(tree.x - cx), math.abs(tree.z - cz)) - 32
		expect(gap >= rules.HIGH_CROWN * tree.radius - 1e-6, "crown in a deck")
		expect((tree.x - cx - 150) ^ 2 + (tree.z - cz) ^ 2 >= 68 ^ 2, "in the guard zone")
		expect((tree.x - cx) ^ 2 + (tree.z - cz) ^ 2 < (60 + rules.SITE_GROVE) ^ 2, "outside of the grove")
		near += if gap < 130 then 1 else 0
	end
	expect(near > 15, "trees beside the deck " .. near)
	expect(#rules.plan(field, cx / 32, cz / 32) > 0, "undergrowth below the deck")
end)

add("logs do not lie through client trees", function(s)
	local field = openField(s.rules, { mix = { { "log", 3, 1, 1.4 } :: { any } } })
	local list, logs = allTrees(s.rules, field), 0
	eachItem(s.rules, field, function(item)
		logs += 1
		for _, tree in list do
			local need = item.radius + tree.trunk / 2
			expect((item.x - tree.x) ^ 2 + (item.z - tree.z) ^ 2 >= need * need, "through a trunk")
		end
	end)
	expect(logs > 100, "logs " .. logs)
end)

add("a layer plans one missing tree cell per call", function(s)
	local field = openField(s.rules)
	local layer = s.rules.treeLayer(field)
	local calls, before, items = 0, 0, nil :: any
	repeat
		items = layer.plan(-31, 115)
		calls += 1
		expect(field.cellCount - before <= 1, "more than one cell")
		before = field.cellCount
	until items ~= nil or calls > 40
	expect(calls > 4 and calls <= 26, "calls " .. calls)
	expect(#items == #s.rules.trees(openField(s.rules), -31, 115), "same trees")
	expect(layer.SPECIES.Baum_1.size[2] == 34 * 1.2, "sizes for the controller")
end)

-- ---------------------------------------------------------------------------------------------- controller

local function newWorld(s: any, change: any?, options: any?, trees: boolean?, load: (() -> number)?)
	local w: any = {
		x = -2048,
		z = 7296,
		time = 0,
		created = 0,
		destroyed = 0,
		visible = {},
		count = 0,
		places = 0,
		hides = 0,
		rays = 0,
		ground = function()
			return { y = 20, nx = 0, ny = 1, nz = 0, material = "LeafyGrass" }
		end,
		around = { boxes = {}, discs = {}, trunks = {} },
	}
	local field = openField(s.rules, options)
	local rules = if trees then s.rules.treeLayer(field) else s.rules.floorLayer(field)
	for key, value in change or {} do
		rules[key] = value
	end
	local tick: any = nil
	local function forget(handle: any)
		if w.visible[handle] then
			w.visible[handle] = nil
			w.count -= 1
		end
	end
	w.rules = rules
	w.scatter = s.start({
		rules = rules,
		load = load,
		now = function()
			return w.time
		end,
		cameraXZ = function()
			return w.x, w.z
		end,
		ground = function(x: number, z: number)
			w.rays += 1
			return w.ground(x, z)
		end,
		obstacles = function()
			return w.around
		end,
		create = function()
			w.created += 1
			return { index = w.created }
		end,
		place = function(handle: any, id: string, placement: any, item: any)
			expect(not w.visible[handle], "placed twice")
			expect(item.id == id and item.x == placement.x, "item")
			w.visible[handle] = { id = id, at = placement }
			w.count += 1
			w.places += 1
		end,
		hide = function(handle: any)
			w.hides += 1
			forget(handle)
		end,
		destroy = function(handle: any)
			w.destroyed += 1
			forget(handle)
		end,
		connectStep = function(fn: any)
			tick = fn
			return function()
				tick = nil
			end
		end,
	})
	function w.run(steps: number)
		for _ = 1, steps do
			w.time += 1 / 60
			w.places, w.rays = 0, 0
			if tick ~= nil then
				tick()
			end
			expect(w.places <= rules.PLACES_PER_STEP, "place budget")
			expect(w.rays <= rules.RAYS_PER_STEP, "ray budget")
			expect(w.count <= rules.MAX_PLANTS, "plant cap")
		end
	end
	function w.connected(): boolean
		return tick ~= nil
	end
	return w
end

add("fills the surroundings within the budgets and stays quiet afterwards", function(s)
	local w = newWorld(s)
	w.run(400)
	expect(w.count > 700, "plants " .. w.count)
	for _, plant in w.visible do
		expect(math.sqrt((plant.at.x - w.x) ^ 2 + (plant.at.z - w.z) ^ 2) < 150 + 23, "too far")
	end
	local before = w.created
	for _ = 1, 60 do
		w.run(1)
		expect(w.places == 0 and w.rays == 0, "still working")
	end
	expect(w.created == before, "created more")
end)

add("terrain that is not streamed in is retried and never gets a default height", function(s)
	local w = newWorld(s)
	local ready = w.ground
	w.ground = function()
		return nil
	end
	w.run(200)
	expect(w.count == 0 and w.created == 0, "planted without ground")
	w.ground = function(x: number, z: number)
		return if x < -2048 then ready(x, z) else nil
	end
	w.run(400)
	expect(w.count > 0, "the streamed half")
	for _, plant in w.visible do
		expect(plant.at.x < -2048 and plant.at.y > 15, "without ground")
	end
	local half = w.count
	w.ground = ready
	w.run(400)
	expect(w.count > half * 1.6, "the rest came later")
end)

add("water, roads and steep slopes on the real ground carry nothing", function(s)
	for _, bad in { { "Water", 1 }, { "Cobblestone", 1 }, { "LeafyGrass", 0.7 } } :: { { any } } do
		local w = newWorld(s)
		w.ground = function(x: number)
			local isBad = x > -2060
			return {
				y = 20,
				nx = 0,
				ny = if isBad then bad[2] else 1,
				nz = 0,
				material = if isBad then bad[1] else "LeafyGrass",
			}
		end
		w.run(400)
		expect(w.count > 0, "nothing at all")
		for _, plant in w.visible do
			expect(plant.at.x <= -2060, bad[1])
		end
	end
end)

add("live buildings, doors and trunks are avoided", function(s)
	local w = newWorld(s)
	w.around = {
		boxes = { { x0 = -2100, x1 = -2060, z0 = 7280, z1 = 7320 } },
		discs = { { x = -2000, z = 7300, r = 14 } },
		trunks = { { x = -2030, z = 7250, r = 3 } },
	}
	w.run(400)
	expect(w.count > 300, "plants")
	for _, plant in w.visible do
		local at, r = plant.at, s.rules.itemRadius(plant.id, plant.at.scale)
		local dx = math.max(-2100 - at.x, 0, at.x + 2060)
		local dz = math.max(7280 - at.z, 0, at.z - 7320)
		expect(math.max(dx, dz) >= r - 1e-6, "in the building")
		expect((at.x + 2000) ^ 2 + (at.z - 7300) ^ 2 >= (14 + r) ^ 2 - 1e-6, "at the door")
		if plant.id == "log" then
			expect((at.x + 2030) ^ 2 + (at.z - 7250) ^ 2 >= (3 + r) ^ 2 - 1e-6, "log through a tree")
		end
	end
end)

add("moving on reuses plants from the pool and keeps the cap", function(s)
	local w = newWorld(s)
	w.run(400)
	local first = w.created
	for _ = 1, 200 do
		w.x += 1.5
		w.run(1)
	end
	w.run(300)
	expect(w.created < first * 1.5, "created " .. w.created .. " after " .. first)
	expect(w.count + w.scatter.stats().pooled + w.destroyed == w.created, "a plant got lost")
	w.x = 5000
	w.run(200)
	expect(w.count == 0, "left behind")
	expect(w.scatter.stats().pooled <= s.rules.FLOOR.MAX_POOL, "pool cap")
end)

add("a low plant cap keeps the nearest cells", function(s)
	local w = newWorld(s, { MAX_PLANTS = 200 })
	w.run(300)
	expect(w.count > 150, "filled")
	w.x += 120
	w.run(600)
	local near = 0
	for _, plant in w.visible do
		near += if math.abs(plant.at.x - w.x) < 100 and math.abs(plant.at.z - w.z) < 100 then 1 else 0
	end
	expect(near > w.count * 0.9, "far plants kept the room")
end)

add("a new marker clears its cells", function(s)
	local w = newWorld(s)
	w.run(400)
	w.around = { boxes = {}, discs = { { x = -2040, z = 7300, r = 40 } }, trunks = {} }
	w.scatter.dropAround(-2040, 7300, 40)
	w.run(400)
	expect(w.count > 300, "the rest stays")
	for _, plant in w.visible do
		expect((plant.at.x + 2040) ^ 2 + (plant.at.z - 7300) ^ 2 >= 40 ^ 2, "inside the marker")
	end
end)

add("logs lie on the slope and not across a hollow", function(s)
	local only = { mix = { { "log", 6, 1, 1 } :: { any } } }
	local w = newWorld(s, nil, only)
	w.ground = function(x: number)
		local n = math.sqrt(1.04)
		return { y = 20 + 0.2 * (x + 2048), nx = -0.2 / n, ny = 1 / n, nz = 0, material = "Grass" }
	end
	w.run(300)
	expect(w.count > 50, "logs on a slope")
	for _, plant in w.visible do
		expect(math.abs(plant.at.nx + 0.2 / math.sqrt(1.04)) < 1e-6 and math.abs(plant.at.nz) < 1e-6, "tilt")
	end
	local hollow = newWorld(s, nil, only)
	hollow.ground = function(x: number)
		return { y = math.abs((x % 12) - 6) * 2, nx = 0, ny = 1, nz = 0, material = "Grass" }
	end
	hollow.run(300)
	expect(hollow.count < w.count / 2, "logs across hollows")
end)

add("the tree layer reaches farther, keeps its own cap and hides what is left behind", function(s)
	local w = newWorld(s, nil, nil, true)
	w.run(900)
	local far = 0
	for _, tree in w.visible do
		local d = math.sqrt((tree.at.x - w.x) ^ 2 + (tree.at.z - w.z) ^ 2)
		expect(d < s.rules.TREES.RADIUS + 46, "too far")
		far += if d > 250 then 1 else 0
	end
	expect(w.count > 400 and far > 150, "trees " .. w.count .. ", far " .. far)
	expect(w.count <= s.rules.TREES.MAX_PLANTS, "cap")
	local capped = newWorld(s, { MAX_PLANTS = 100 }, nil, true)
	capped.run(900)
	expect(capped.count > 80 and capped.count <= 100, "own cap")
	w.x = 5000
	w.run(400)
	expect(w.count == 0, "left behind")
end)

add("triangles are capped and a low frame rate lowers the caps", function(s)
	local capped = newWorld(s, { MAX_TRIANGLES = 3800 * 150 }, nil, true)
	capped.run(900)
	expect(capped.count > 120 and capped.count <= 150, "triangle cap " .. capped.count)
	expect(capped.scatter.stats().triangles == capped.count * 3800, "sum of the triangles")
	local share = 1
	local w = newWorld(s, { MAX_PLANTS = 300 }, nil, true, function()
		return share
	end)
	w.run(900)
	local full = w.count
	expect(full > 280, "full")
	share = 0.5
	w.run(300)
	expect(w.count <= 150 and w.count > 120, "half " .. w.count)
	local created, places = w.created, 0
	for _ = 1, 120 do
		w.run(1)
		places += w.places
	end
	expect(places == 0 and w.created == created, "it does not settle")
	share = 1
	w.run(600)
	expect(w.count > 280, "back again")
	local step = s.scatter.governor()
	expect(step(1 / 60) == 1, "starts full")
	local value = 1
	for _ = 1, 20 * 60 do
		value = step(1 / 20)
	end
	expect(math.abs(value - s.scatter.LOAD.SMALLEST) < 1e-6, "lowest " .. value)
	for _ = 1, 60 * 200 do
		value = step(1 / 60)
	end
	expect(value == 1, "recovers " .. value)
	expect(step(5) == 1, "a pause is no frame rate")
end)

add("no mask means no plants, stop removes everything", function(s)
	local field = s.rules.field({}, { trees = TREES })
	expect(#s.rules.floorLayer(field).cells(-2048, 7296) == 0, "floor without a mask")
	expect(#s.rules.treeLayer(field).cells(-2048, 7296) == 0, "trees without a mask")
	expect(#s.rules.trees(field, -32, 114) == 0 and #s.rules.plan(field, -64, 228) == 0, "planned")
	for _, trees in { false, true } do
		local w = newWorld(s, nil, nil, trees)
		w.run(200)
		expect(w.count > 0, "nothing to remove")
		w.scatter.stop()
		expect(not w.connected() and w.count == 0 and w.destroyed == w.created, "left something")
		w.scatter.stop()
	end
end)

add("the client script is presentation only", function(s)
	local source = s.read("src/client/EldoriaForestScatter.client.luau")
	for _, flag in
		{
			"Anchored = true",
			"CanCollide = false",
			"CanQuery = false",
			"CanTouch = false",
		}
	do
		expect(string.find(source, "part." .. flag, 1, true), flag)
	end
	-- Solid are only the trunk and fallen logs, and no raycast may stop at them.
	expect(
		string.find(source, 'plant.CanCollide = Rules.SPECIES[id].lie == "log"', 1, true),
		"logs are obstacles, plants are not"
	)
	local _, solid = string.gsub(source, "CanCollide = true", "")
	expect(solid == 1 and string.find(source, "trunk.CanCollide = true", 1, true), "trunk collision")
	expect(string.find(source, "trunk.CanQuery = false", 1, true), "trunk query")
	for _, word in { 'GetService("Lighting")', "RemoteEvent", "FireServer" } do
		expect(not string.find(source, word, 1, true), word)
	end
	expect(string.find(source, "PlaceConfig.realmOf(game.PlaceId) ~= Rules.PLACE", 1, true), "place gate")
	expect(s.rules.PLACE == "four", "only the combined place")
end)

return cases
