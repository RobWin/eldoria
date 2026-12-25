--!strict
-- Tests for the client-only forest floor: ForestScatterRules (plan, every exclusion, mask) and the ForestScatter
-- controller with a fake world. Not covered: the look, real terrain, streaming and the frame rate.
-- Subject: { rules, start, contains, pois, read } (tests/run.luau).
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

local function eachItem(rules: any, rect: any, mask: any, visit: (any) -> ())
	for ix = 0, (rect.x1 - rect.x0) / rules.CELL - 1 do
		for iz = 0, (rect.z1 - rect.z0) / rules.CELL - 1 do
			for _, item in rules.plan(rect, ix, iz, mask) do
				visit(item)
			end
		end
	end
end

-- A small wood without anything in it.
local function openRect(rules: any, change: any?): any
	local rect = table.clone(rules.RECTS[1])
	rect.roads, rect.keepOut, rect.threshold = {}, {}, -10
	for key, value in change or {} do
		rect[key] = value
	end
	return rect
end

-- ---------------------------------------------------------------------------------------------- data

add("rectangles fit the grids and lie in their region", function(s)
	expect(#s.rules.RECTS == 2, "one human and one elf rectangle")
	for _, rect in s.rules.RECTS do
		for _, side in { rect.x1 - rect.x0, rect.z1 - rect.z0 } do
			expect(side > 0 and side % s.rules.CELL == 0, rect.id .. " fits the cells")
			expect(side % (s.rules.MASK_GRID * 4) == 0, rect.id .. " fits the mask digits")
		end
		for _, x in { rect.x0, rect.x1 } do
			for _, z in { rect.z0, rect.z1 } do
				expect(s.contains(rect.region, x, z), rect.id .. " corner outside " .. rect.region)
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
		for _, tree in { "oak", "birch", "sapling", "silverleaf", "blossom", "maple", "willow" } do
			expect(not string.find(spec.source, tree, 1, true), name .. " is a tree")
		end
	end
	expect(count == 15, "15 templates")
	for _, rect in s.rules.RECTS do
		for _, mix in { rect.mix, rect.carpet or {} } do
			for _, row in mix do
				expect(s.rules.SPECIES[row[1]] ~= nil, "unknown species " .. row[1])
			end
		end
	end
end)

add("roads are those of vr_landscape", function(s)
	local block = string.match(s.read("tools/studio/vr_landscape.luau"), "local ROADS = (%b{})") :: string
	for _, rect in s.rules.RECTS do
		for text in string.gmatch(block, '"([^"]+)"') do
			local width, points = string.match(text, "^(%d+):(.*)$")
			local n = {}
			for number in string.gmatch(points :: string, "[^,]+") do
				table.insert(n, tonumber(number) :: number)
			end
			for i = 1, #n - 3, 2 do
				for k = 0, 40 do
					local x, z = n[i] + (n[i + 2] - n[i]) * k / 40, n[i + 1] + (n[i + 3] - n[i + 1]) * k / 40
					if x >= rect.x0 and x <= rect.x1 and z >= rect.z0 and z <= rect.z1 then
						local edge = s.rules.roadDistance(rect, x, z)
						expect(
							edge <= -(tonumber(width) :: number) / 2 + 0.01,
							rect.id .. " misses road " .. text
						)
					end
				end
			end
		end
	end
end)

add("every place of the map data near a rectangle is kept free", function(s)
	for _, rect in s.rules.RECTS do
		for _, poi in s.pois do
			local dx = math.max(rect.x0 - poi.x, 0, poi.x - rect.x1)
			local dz = math.max(rect.z0 - poi.z, 0, poi.z - rect.z1)
			if math.sqrt(dx * dx + dz * dz) < poi.radius then
				local found = false
				for _, disc in rect.keepOut do
					found = found or (disc.x == poi.x and disc.z == poi.z and disc.r >= poi.radius)
				end
				expect(found, rect.id .. " misses " .. poi.id)
			end
		end
	end
end)

-- ---------------------------------------------------------------------------------------------- plan

add("plans are repeatable, dense and capped", function(s)
	for _, rect in s.rules.RECTS do
		local total, planted, bluebells = 0, 0, 0
		for ix = 0, 31 do
			for iz = 0, 31 do
				local a, b = s.rules.plan(rect, ix, iz, {}), s.rules.plan(rect, ix, iz, {})
				expect(#a == #b and #a <= s.rules.MAX_PER_CELL, "count")
				for i, item in a do
					expect(item.x == b[i].x and item.yaw == b[i].yaw and item.id == b[i].id, "repeatable")
					expect(
						math.floor((item.x - rect.x0) / 32) == ix
							and math.floor((item.z - rect.z0) / 32) == iz,
						"inside its cell"
					)
					bluebells += if item.id == "bluebell" then 1 else 0
				end
				total += #a
				planted += if #a > 0 then 1 else 0
			end
		end
		expect(planted > 300 and total / planted > 8, rect.id .. " is too thin")
		expect((bluebells > 1000) == (rect.id == "elf"), rect.id .. " bluebells " .. bluebells)
	end
	expect(
		#s.rules.plan(s.rules.RECTS[1], -1, 0, {}) == 0 and #s.rules.plan(s.rules.RECTS[1], 32, 0, {}) == 0,
		"outside"
	)
end)

add("roads stay free with the whole plant", function(s)
	for _, rect in s.rules.RECTS do
		eachItem(s.rules, rect, {}, function(item)
			expect(s.rules.roadDistance(rect, item.x, item.z) >= item.radius, "on a road")
		end)
	end
	local rect = openRect(s.rules, { roads = { "20:-2560,7000,-1536,7000" } })
	local beside = 0
	eachItem(s.rules, rect, {}, function(item)
		expect(math.abs(item.z - 7000) >= 10 + item.radius, "on the test road")
		beside += if math.abs(item.z - 7000) < 40 then 1 else 0
	end)
	expect(beside > 50, "but plants grow beside it")
end)

for _, kind in
	{
		{ "start points", "RunStart" },
		{ "extraction points", "ExtractionPoint" },
		{ "camps", "EnemyCamp" },
		{ "loot sites", "LootContainer" },
		{ "doors", "EldoriaOpenable" },
	}
do
	add(kind[1] .. " stay free", function(s)
		local r = s.rules.MARKERS[kind[2]]
		expect(type(r) == "number" and r >= 14, "radius of " .. kind[2])
		local rect = openRect(s.rules, { keepOut = { { x = -2000, z = 7200, r = r } } })
		eachItem(s.rules, rect, {}, function(item)
			expect((item.x + 2000) ^ 2 + (item.z - 7200) ^ 2 >= (r + item.radius) ^ 2 - 1e-6, "inside")
		end)
	end)
end

add("the designed starts and camps stay free", function(s)
	for _, rect in s.rules.RECTS do
		eachItem(s.rules, rect, {}, function(item)
			for _, disc in rect.keepOut do
				local d = math.sqrt((item.x - disc.x) ^ 2 + (item.z - disc.z) ^ 2)
				expect(d >= disc.r + item.radius - 1e-6, "too close")
			end
		end)
	end
end)

add("baked buildings stay free with the whole plant", function(s)
	local rect = openRect(s.rules)
	local x0, z0 = rect.x0 + 50 * 8, rect.z0 + 40 * 8
	local text = s.rules.encodeMask(rect, function(ix, iz)
		return ix >= 50 and ix < 56 and iz >= 40 and iz < 45
	end)
	local mask = s.rules.decodeMask(rect, text)
	local around = 0
	eachItem(s.rules, rect, mask, function(item)
		local dx = math.max(x0 - item.x, 0, item.x - (x0 + 48))
		local dz = math.max(z0 - item.z, 0, item.z - (z0 + 40))
		expect(math.max(dx, dz) >= item.radius - 1e-6, "in the building")
		around += if math.max(dx, dz) < 30 then 1 else 0
	end)
	expect(around > 20, "plants around it")
end)

add("mask survives the round trip and refuses foreign text", function(s)
	local rect = s.rules.RECTS[2]
	local function pattern(ix: number, iz: number): boolean
		return (ix * 7 + iz * 13) % 5 == 0
	end
	local text = s.rules.encodeMask(rect, pattern)
	local mask = s.rules.decodeMask(rect, text)
	for ix = 0, 127 do
		for iz = 0, 127 do
			expect((mask[iz * 128 + ix] == true) == pattern(ix, iz), "field " .. ix .. "," .. iz)
		end
	end
	for _, bad in { "", string.sub(text, 2), "g" .. string.sub(text, 2), 5 :: any } do
		expect(s.rules.decodeMask(rect, bad) == nil, "accepted a bad mask")
	end
	expect(s.rules.decodeMask(rect, nil) == nil, "accepted a missing mask")
	expect(s.rules.maskKey(rect) ~= s.rules.maskKey(s.rules.RECTS[1]), "keys differ")
end)

add("only flat forest ground carries plants", function(s)
	expect(s.rules.groundAllowed("LeafyGrass", 1) and s.rules.groundAllowed("Grass", 0.9), "forest floor")
	expect(not s.rules.groundAllowed("Grass", math.cos(math.rad(31))), "steep slope")
	for _, material in { "Water", "Cobblestone", "Ground", "Mud", "Sand", "Rock", "CrackedLava" } do
		expect(not s.rules.groundAllowed(material, 1), material)
	end
end)

add("cells come nearest first and only within the radius", function(s)
	local rect = s.rules.RECTS[1]
	local list = s.rules.cellsNear(-2048, 7296, 150)
	expect(#list > 50 and #list < 90, "count " .. #list)
	for i, near in list do
		expect(near.rect == rect and near.distance <= 150, "near")
		expect(i == 1 or near.distance >= list[i - 1].distance, "order")
	end
	expect(#s.rules.cellsNear(3000, 3000, 150) == 0, "nothing elsewhere")
end)

-- ---------------------------------------------------------------------------------------------- controller

local function newWorld(s: any, change: any?)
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
	local rules = setmetatable({ RECTS = { openRect(s.rules) } }, { __index = s.rules })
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
		masks = w.masks or { human = {} },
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
		place = function(handle: any, id: string, placement: any)
			expect(not w.visible[handle], "placed twice")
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
	expect(w.scatter.stats().pooled <= s.rules.MAX_POOL, "pool cap")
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
	local only = { { "log", 6, 1, 1 } :: { any } }
	local w = newWorld(s, { RECTS = { openRect(s.rules, { mix = only }) } })
	w.ground = function(x: number)
		local n = math.sqrt(1.04)
		return { y = 20 + 0.2 * (x + 2048), nx = -0.2 / n, ny = 1 / n, nz = 0, material = "Grass" }
	end
	w.run(300)
	expect(w.count > 50, "logs on a slope")
	for _, plant in w.visible do
		expect(math.abs(plant.at.nx + 0.2 / math.sqrt(1.04)) < 1e-6 and math.abs(plant.at.nz) < 1e-6, "tilt")
	end
	local hollow = newWorld(s, { RECTS = { openRect(s.rules, { mix = only }) } })
	hollow.ground = function(x: number)
		return { y = math.abs((x % 12) - 6) * 2, nx = 0, ny = 1, nz = 0, material = "Grass" }
	end
	hollow.run(300)
	expect(hollow.count < w.count / 2, "logs across hollows")
end)

add("no mask means no plants, stop removes everything", function(s)
	local connected = false
	s.start({
		rules = s.rules,
		masks = {},
		connectStep = function()
			connected = true
			return function() end
		end,
	})
	expect(not connected, "runs without a mask")
	local w = newWorld(s)
	w.run(200)
	w.scatter.stop()
	expect(not w.connected() and w.count == 0 and w.destroyed == w.created, "left something")
	w.scatter.stop()
end)

add("the client script is presentation only", function(s)
	local source = s.read("src/client/EldoriaForestScatter.client.luau")
	for _, flag in
		{
			"Anchored = true",
			"CanCollide = false",
			"CanQuery = false",
			"CanTouch = false",
			"CastShadow = false",
		}
	do
		expect(string.find(source, "part." .. flag, 1, true), flag)
	end
	for _, word in { 'GetService("Lighting")', "RemoteEvent", "FireServer" } do
		expect(not string.find(source, word, 1, true), word)
	end
	expect(string.find(source, "PlaceConfig.realmOf(game.PlaceId) ~= Rules.PLACE", 1, true), "place gate")
	expect(s.rules.PLACE == "four", "only the combined place")
end)

return cases
