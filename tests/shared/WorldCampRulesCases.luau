--!strict
-- Tests for the hideout models as scenery on the normal maps: the pure site rules (WorldCampRules), the authored sandbox
-- spawn list (SandboxSpawns) and the wiring of the server scripts (checked in the source). No Studio run: terrain, obstacle
-- queries, the look of the placed models and the walk into a house are NOT covered.
-- Subject: { rules, spawns, data, roblox, read(path) -> string }.
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = name, run = run })
end

local function eq(got: any, want: any, message: string)
	assert(got == want, message .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

local function near(a: number, b: number, tolerance: number, message: string)
	assert(math.abs(a - b) <= tolerance, message .. ": " .. tostring(a) .. " vs " .. tostring(b))
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

add("rotate equals the Roblox yaw turn", function(ctx)
	local Vector3, CFrame = ctx.roblox.Vector3, ctx.roblox.CFrame
	for _, yaw in { 0, 0.7, math.pi / 2, math.pi, 4.1 } do
		local want = CFrame.Angles(0, yaw, 0) * Vector3.new(3, 0, -5)
		local x, z = ctx.rules.rotate(yaw, 3, -5)
		near(x, want.X, 1e-6, "x")
		near(z, want.Z, 1e-6, "z")
	end
end)

add("the house constants match the generated hideout data", function(ctx)
	local house, h = ctx.data.stages.house, ctx.rules.HOUSE
	local foundation
	for _, module in house.modules do
		if module.name == "foundation" then
			foundation = module
		end
	end
	near(foundation.extent[1] / 2, h.halfX, 0.05, "half width")
	near(foundation.extent[3] / 2, h.halfZ, 0.05, "half depth")
	near(house.chest.centre[2] - h.chestHalf, h.floorRise, 0.001, "the chest stands on the floor top")
	local plinth, step, farthest = nil, nil, 0
	for _, proxy in house.proxies do
		if proxy.name == "COL plinth" then
			plinth = proxy
		elseif proxy.name == "COL step 2" then
			step = proxy
		end
		if proxy.pos[3] + proxy.size[3] / 2 > farthest then
			farthest = proxy.pos[3] + proxy.size[3] / 2
		end
	end
	near(plinth.pos[2] - plinth.size[2] / 2, 0, 0.001, "the plinth starts at the origin")
	near(plinth.size[2], h.plinthRise, 0.001, "plinth rise")
	assert(h.doorZ > step.pos[3] + step.size[3] / 2, "the door ground is sampled in front of the last step")
	assert(h.frontZ > farthest, "the approach box covers every box of the house")
	assert(h.doorZ < h.frontZ, "door samples lie inside the approach")
end)

add("SandboxSpawns keeps the order and the coordinates of the old spawnDefs", function(ctx)
	local list = ctx.spawns.list
	eq(#list, 45, "entries")
	local want: { { any } } = {
		{ 1, "GOBLIN", 420, 338 },
		{ 2, "GOBLIN", 430, 344 },
		{ 3, "GOBLIN", 412, 348 },
		{ 4, "GOBLIN", 425, 329 },
		{ 5, "KOBOLD", 400, 345 },
		{ 7, "WOLF", 80, 280 },
		{ 15, "BANDIT", 330, -230 },
		{ 20, "SKELETON", -140, -730 },
		{ 37, "SLIME", 60, 100 },
		{ 40, "ORCRAIDER", 280, -230 },
		{ 45, "ELFROGUE", -74, -672 },
	}
	for _, row in want do
		local entry = list[row[1]]
		eq(entry.kind, row[2], "kind " .. row[1])
		eq(entry.x, row[3], "x " .. row[1])
		eq(entry.z, row[4], "z " .. row[1])
	end
	local server = ctx.read("src/server/EldoriaServer.server.luau")
	local configs = string.match(server, "local spawnConfigs = (%b{})")
	assert(configs, "the server maps kinds to configs")
	local seen: { [string]: boolean } = {}
	for _, entry in list do
		seen[entry.kind] = true
		assert(has(configs, `{entry.kind} = {entry.kind},`), entry.kind .. " has a config")
	end
	assert(has(server, "for i, def in ipairs(spawnDefs) do"), "the source-pinned spawn loop stays")
	assert(has(server, "SandboxSpawns.list"), "the server reads the list")
	assert(not has(server, "table.insert(spawnDefs, { GOBLIN"), "no second hard-coded list")
end)

add("clusterCamps groups the authored spawns into camps", function(ctx)
	local camps = ctx.rules.clusterCamps(ctx.spawns.list, ctx.rules.CLUSTER_LINK)
	assert(#camps >= 3, "several camps")
	local goblin = nil
	for _, camp in camps do
		assert(camp.count >= 2, "a camp has at least two spawns")
		if ctx.rules.distance(camp.x, camp.z, 419, 335) < 30 then
			goblin = camp
		end
	end
	assert(goblin and goblin.count >= 6, "the goblin camp is one camp")
	local pair = ctx.rules.clusterCamps({ { x = 0, z = 0 }, { x = 100, z = 0 }, { x = 200, z = 0 } }, 60)
	eq(#pair, 0, "single spawns are no camp")
	local chain = ctx.rules.clusterCamps({ { x = 0, z = 0 }, { x = 50, z = 0 }, { x = 100, z = 0 } }, 60)
	eq(#chain, 1, "single linkage")
	eq(chain[1].x, 50, "centre")
end)

add("campCandidates: on the 55-95 ring, the tent door looks at the fire", function(ctx)
	local rules = ctx.rules
	local list = rules.campCandidates({ x = 10, z = -20 }, 3)
	eq(#list, 60, "candidates")
	for _, c in list do
		local d = rules.distance(c.fx, c.fz, 10, -20)
		assert(d >= rules.RING_MIN - 1e-6 and d <= rules.RING_MAX + 1e-6, "ring " .. d)
		near(rules.distance(c.fx, c.fz, c.tx, c.tz), rules.TENT_DISTANCE, 1e-6, "tent distance")
		local dx, dz = rules.rotate(c.tentYaw, 0, 1)
		local toFire = { c.fx - c.tx, c.fz - c.tz }
		local length = math.sqrt(toFire[1] ^ 2 + toFire[2] ^ 2)
		near(dx, toFire[1] / length, 1e-6, "door x")
		near(dz, toFire[2] / length, 1e-6, "door z")
	end
	eq(list[1].ring, 55, "the nearest ring comes first")
	local again = rules.campCandidates({ x = 10, z = -20 }, 3)
	eq(again[7].fx, list[7].fx, "deterministic")
end)

add("campClear: spawn points, patrol segments and the round radius block, far ones do not", function(ctx)
	local rules = ctx.rules
	local c = { fx = 0, fz = 0, tx = 17, tz = 0 }
	local ok = rules.campClear(c, { { x = 200, z = 0, r = 10, kind = "spawn" } })
	eq(ok, true, "far spawn")
	local free, kind = rules.campClear(c, { { x = 3, z = 3, r = 1, kind = "spawn" } })
	eq(free, false, "spawn on the fire")
	eq(kind, "spawn", "kind")
	local segFree, segKind =
		rules.campClear(c, { { ax = -30, az = 0, bx = 40, bz = 0, r = 5, kind = "patrol" } })
	eq(segFree, false, "a patrol segment through the camp")
	eq(segKind, "patrol", "segment kind")
	local near2 = rules.campClear(c, { { x = 17 + 11 + 5, z = 0, r = 1, kind = "chest" } })
	eq(near2, false, "margin counts")
	local area, areaKind = rules.campClear(c, { { x = 60, z = 0, r = 60, kind = "camp area" } })
	eq(area, false, "round radius")
	eq(areaKind, "camp area", "area kind")
end)

add("selectCamps: caps at 12, remembers placed camps, counts the reasons", function(ctx)
	local rules = ctx.rules
	local anchors = {}
	for i = 1, 20 do
		table.insert(anchors, { x = i * 1000, z = 0 })
	end
	local calls = 0
	local result = rules.selectCamps(anchors, {}, function()
		calls += 1
		return true, nil
	end)
	eq(result.placed, 12, "cap")
	eq(result.skipped["camp cap"], 8, "capped camps are counted")
	eq(calls, 12, "no work after the cap")

	local refused = rules.selectCamps({ { x = 0, z = 0 } }, {}, function()
		return false, "slope"
	end)
	eq(refused.placed, 0, "nothing placed")
	eq(refused.skipped.slope, 1, "the reason of the last refusal")

	-- two anchors on the same spot: the second one needs another side, the sites never overlap
	local sites: { any } = {}
	local twin = rules.selectCamps({ { x = 0, z = 0 }, { x = 0, z = 0 } }, {}, function(c)
		table.insert(sites, c)
		return true, nil
	end)
	eq(twin.placed, 2, "both placed")
	assert(
		rules.distance(sites[1].fx, sites[1].fz, sites[2].fx, sites[2].fz) > rules.FIRE_RADIUS * 2,
		"separate sites"
	)
	local walled = rules.selectCamps(
		{ { x = 0, z = 0 } },
		{ { x = 0, z = 0, r = 120, kind = "camp area" } },
		function()
			error("must not be asked")
		end
	)
	eq(walled.skipped["camp area"], 1, "no free site by clearance")
end)

add("houseOptions put the house chest spot on the existing chest for every turn", function(ctx)
	local rules = ctx.rules
	local centre = ctx.data.stages.house.chest.centre
	local seen: { [number]: boolean } = {}
	for _, opt in rules.houseOptions(123.5, -77.25, centre, 2) do
		local rx, rz = rules.rotate(opt.yaw, centre[1], centre[3])
		near(opt.ox + rx, 123.5, 1e-6, "chest x")
		near(opt.oz + rz, -77.25, 1e-6, "chest z")
		seen[opt.yaw] = true
	end
	eq(rules.houseOptions(0, 0, centre, 2)[1].yaw, math.pi, "the start turn rotates")
	local count = 0
	for _ in seen do
		count += 1
	end
	eq(count, 4, "four different turns")
end)

add("houseLevel: floor on the highest ground + 0.2, spread and door step are bounded", function(ctx)
	local rules = ctx.rules
	local function flat(v: number): { number? }
		local t: { number? } = {}
		for i = 1, 25 do
			t[i] = v
		end
		return t
	end
	local foot = flat(10)
	foot[7] = 14
	local level = rules.houseLevel(foot, 25, { 12.8, 12.8, 12.8 }, 3)
	assert(level, "spread 4 and a door step of 1.5 pass")
	near(level.floorTop, 14.2, 1e-6, "floor top")
	near(level.originY, 14.2 - rules.HOUSE.floorRise, 1e-6, "origin")
	near(level.skirtBottom, 9.5, 1e-6, "skirt reaches below the lowest ground")
	local _, steep = rules.houseLevel(foot, 25, { 12.6, 14, 14 }, 3)
	eq(steep, "door step", "a step above 1.5")
	foot[7] = 14.1
	local _, slope = rules.houseLevel(foot, 25, { 14, 14, 14 }, 3)
	eq(slope, "slope", "spread above 4")
	foot[7] = 10
	local holes: { number? } = { 10, nil, 10 }
	local _, water = rules.houseLevel(holes, 3, { 10 }, 1)
	eq(water, "water", "water under the house")
	local _, doorWater = rules.houseLevel(foot, 25, holes, 3)
	eq(doorWater, "door water", "water at the door")
	local _, blocked = rules.houseLevel(foot, 25, { 10, 12, 10 }, 3)
	eq(blocked, "door blocked", "ground above the floor in front of the door")
end)

add("campLevel: flat ground only, water refused", function(ctx)
	local rules = ctx.rules
	local y = rules.campLevel({ 5, 5.5, 6, 5, 5, 5, 5, 5, 5 }, 9)
	near(y :: number, 5.8, 1e-6, "highest - 0.2")
	local _, slope = rules.campLevel({ 5, 5, 6.6, 5, 5, 5, 5, 5, 5 }, 9)
	eq(slope, "slope", "slope")
	local holed: { number? } = { 5, nil, 5, 5, 5, 5, 5, 5, 5 }
	local _, water = rules.campLevel(holed, 9)
	eq(water, "water", "water")
end)

add("houseSamples: grid on the foundation, door points in front of the door", function(ctx)
	local rules = ctx.rules
	local opt = { yaw = math.pi / 2, ox = 100, oz = 50 }
	local foot, door = rules.houseSamples(opt)
	eq(#foot, 25, "grid")
	eq(#door, 3, "door points")
	-- yaw 90 degrees: the door (+z) looks along +x
	for _, p in door do
		near(p.x, 100 + rules.HOUSE.doorZ, 1e-6, "door ground in front")
	end
	for _, p in foot do
		assert(
			math.abs(p.x - 100) <= rules.HOUSE.halfZ + 1e-6 and math.abs(p.z - 50) <= rules.HOUSE.halfX + 1e-6,
			"foundation sample"
		)
	end
end)

add(
	"houseClear: the approach and the footprint block, behind and far away do not, the own chest is ignored",
	function(ctx)
		local rules = ctx.rules
		local opt = { yaw = 0, ox = 0, oz = 0 }
		local ok = rules.houseClear(opt, { { x = 0, z = 60, r = 2, kind = "start" } })
		eq(ok, true, "beyond the approach")
		local blocked, kind = rules.houseClear(opt, { { x = 0, z = 28, r = 2, kind = "start" } })
		eq(blocked, false, "in the approach")
		eq(kind, "start", "kind")
		local inside = rules.houseClear(opt, { { x = 10, z = 0, r = 1, kind = "pickup" } })
		eq(inside, false, "inside the footprint")
		local ownChest =
			rules.houseClear(opt, { { x = 15, z = -15.5, r = 6, kind = "chest", id = "mine" } }, "mine")
		eq(ownChest, true, "own chest ignored")
		local otherChest =
			rules.houseClear(opt, { { x = 15, z = -15.5, r = 6, kind = "chest", id = "other" } }, "mine")
		eq(otherChest, false, "another chest in the house blocks")
		local segment =
			rules.houseClear(opt, { { ax = -80, az = 0, bx = 80, bz = 0, r = 3, kind = "patrol" } })
		eq(segment, false, "a patrol segment through the house")
		local behind = { { x = 0, z = -28.5, r = 0, kind = "start" } }
		eq(rules.houseClear({ yaw = 0, ox = 0, oz = 0 }, behind), true, "behind the house")
		eq(
			rules.houseClear({ yaw = math.pi, ox = 0, oz = 0 }, behind),
			false,
			"the approach turns with the house"
		)
	end
)

add("selectHouses: no house near an enemy spawn, caps at 4, next turn when one is refused", function(ctx)
	local rules = ctx.rules
	local centre = ctx.data.stages.house.chest.centre
	local chests = {
		{ x = 0, z = 0, id = "a" },
		{ x = 0, z = -0.2, id = "b" }, -- 75.1 from the spawn: allowed
		{ x = 74.9, z = 500, id = "c" },
	}
	local spawns = { { x = 0, z = 74.9 } }
	local asked: { any } = {}
	local result = rules.selectHouses(chests, spawns, {}, centre, function(_, chest)
		table.insert(asked, chest.id)
		return true, nil
	end)
	eq(result.skipped["enemy near"], 1, "chest a has a spawn within 75")
	eq(table.concat(asked :: any, ","), "b,c", "the others are asked")
	eq(result.placed, 2, "placed")

	local many = {}
	for i = 1, 9 do
		table.insert(many, { x = i * 1000, z = 0, id = i })
	end
	eq(
		rules.selectHouses(many, {}, {}, centre, function()
			return true, nil
		end).placed,
		4,
		"cap"
	)

	local turns = {}
	local second = rules.selectHouses({ { x = 0, z = 0, id = "x" } }, {}, {}, centre, function(opt)
		table.insert(turns, opt.yaw)
		return #turns == 3, "door step"
	end)
	eq(second.placed, 1, "the third turn is taken")
	eq(#turns, 3, "tried one turn after the other")
	local refused = rules.selectHouses({ { x = 0, z = 0, id = "x" } }, {}, {}, centre, function()
		return false, "obstacle"
	end)
	eq(refused.placed, 0, "none")
	eq(refused.skipped.obstacle, 1, "one reason per chest")
end)

add(
	"blocks: any collidable part, large visible canopies; markers and small or invisible parts do not",
	function(ctx)
		local blocks = ctx.rules.blocks
		local function part(over: any): any
			local base = { marker = false, canCollide = false, transparency = 0, size = { 2, 2, 2 } }
			for key, value in over do
				base[key] = value
			end
			return base
		end
		eq(blocks(part({ canCollide = true })), true, "collidable")
		eq(blocks(part({ canCollide = true, transparency = 1 })), true, "invisible wall")
		eq(blocks(part({ canCollide = true, marker = true })), false, "marker")
		eq(blocks(part({ size = { 14, 6, 14 } })), true, "canopy")
		eq(blocks(part({ size = { 4, 3, 4 } })), false, "small decoration")
		eq(blocks(part({ size = { 14, 6, 14 }, transparency = 0.95 })), false, "large but invisible")
		eq(blocks(part({ size = { 14, 6, 14 }, marker = true })), false, "large marker")
	end
)

add("describe lists the reasons in a fixed order", function(ctx)
	eq(ctx.rules.describe({}), "none", "empty")
	eq(ctx.rules.describe({ slope = 2, water = 1 }), "slope=2, water=1", "sorted")
	local into: { [string]: number } = { slope = 1 }
	ctx.rules.merge(into, { slope = 2, obstacle = 1 })
	eq(into.slope, 3, "merged")
	eq(into.obstacle, 1, "new key")
end)

add(
	"wiring: hub excluded, no chest module or chest box, atomic streaming, chests signalled on both paths",
	function(ctx)
		local camps = ctx.read("src/server/WorldCamps.server.luau")
		local gateAt = string.find(camps, 'placeBoot.role == "hub"', 1, true)
		local firstEffect = string.find(camps, "Instance.new", 1, true)
		assert(gateAt and firstEffect and gateAt < firstEffect, "the hub gate comes before any instance")
		for _, needle in
			{
				"NO_CHEST_MODULE = { chest = true }",
				'NO_CHEST_BOX = { ["COL chest"] = true }',
				"skipModules = NO_CHEST_MODULE, skipProxies = NO_CHEST_BOX",
				"Enum.ModelStreamingMode.Atomic",
				'WaitForChild("EldoriaChestsDone", CHESTS_TIMEOUT)',
				"houses: chests signal timeout",
				"RealmLayout",
				"SandboxSpawns",
				'workspace:FindFirstChild("LootChests")',
				"waitPlots()",
				"PLOT_TIMEOUT = 20",
				"MARKER_TAGS",
				"Pickups",
				"PivotTo",
				"library.stop()",
				"WorldCamps:",
				"Rules.realmSites(",
				"Rules.markerExclusions(markers)",
				"Rules.houseExclusions(exclusions)",
			}
		do
			assert(has(camps, needle), "WorldCamps: " .. needle)
		end
		assert(not has(camps, "ProximityPrompt"), "scenery has no prompt")
		assert(not has(camps, "GrantItem"), "scenery grants nothing")
		local chests = ctx.read("src/server/EldoriaLootChests.server.luau")
		local _, announced = string.gsub(chests, "announceChestsDone%(%)", "")
		eq(announced, 3, "defined once and called on the realm and the sandbox path")
		local realmAt =
			string.find(chests, "placeRealmChests()\n\tplaceHouseContainers()\n\treturn\n", 1, true)
		assert(realmAt, "the realm path still returns after placing")
		local listAt = string.find(chests, "for _, loc in ipairs(LOCATIONS) do", 1, true)
		local lastCall =
			string.find(chests, 'print("[Eldoria] Loot chests placed.")\nannounceChestsDone()', 1, true)
		assert(listAt and lastCall and lastCall > listAt, "the sandbox path signals after its list")
		local realmBody = string.match(chests, "local function placeRealmChests%(%).-\nend\n")
		assert(
			realmBody and has(realmBody, "announceChestsDone()"),
			"the realm path signals after its placement"
		)
		local settlement = ctx.read("src/server/EldoriaSettlement.server.luau")
		assert(has(settlement, "FallbackHomePlot"), "the fallback plots WorldCamps waits for still exist")
	end
)

add("ring distances: sandbox unchanged, a guarded radius pushes the ring outside the area", function(ctx)
	local function same(got: { number }, want: { number }, message: string)
		eq(#got, #want, message .. " count")
		for i, v in want do
			eq(got[i], v, message .. " " .. i)
		end
	end
	same(ctx.rules.ringDistances(nil), { 55, 65, 75, 85, 95 }, "no radius")
	same(ctx.rules.ringDistances(25), { 55, 65, 75, 85, 95 }, "radius 25")
	same(ctx.rules.ringDistances(90), { 103, 113, 123, 133, 143 }, "radius 90")
	same(ctx.rules.ringDistances(250), { 263, 273, 283, 293, 303 }, "radius 250")
	local seen: { [number]: boolean } = {}
	for _, c in ctx.rules.campCandidates({ x = 0, z = 0, radius = 90 }, 1) do
		seen[c.ring] = true
	end
	assert(seen[103] and seen[143] and not seen[55], "candidates follow the radius")
	for _, c in ctx.rules.campCandidates({ x = 0, z = 0 }, 1) do
		assert(c.ring >= 55 and c.ring <= 95, "sandbox candidates stay on 55-95")
	end
end)

add(
	"realm plan: a camp with the default guard radius still gets a camp site; routes give no anchor",
	function(ctx)
		local function marker(x: number, z: number, attributes: { [string]: any }?): any
			return {
				instance = {
					GetAttribute = function(_self: any, key: string): any
						return if attributes then attributes[key] else nil
					end,
					GetChildren = function(_self: any): { any }
						return {} -- no SpawnPoint parts
					end,
				},
				position = { X = x, Y = 10, Z = z },
			}
		end
		local world: any = {
			lootContainers = function()
				return {}
			end,
			runStarts = function()
				return { marker(-900, 0) }
			end,
			enemyCamps = function()
				return { marker(0, 0) } -- no GuardRadius: RealmPlan's default
			end,
			patrolPoints = function()
				return {
					marker(1500, 0, { Route = "Road", Order = 1 }),
					marker(1600, 0, { Route = "Road", Order = 2 }),
				}
			end,
			freeExtractionPoints = function()
				return {}
			end,
			mapBounds = function()
				return nil
			end,
			spawnZones = function()
				return {}
			end,
		}
		local plan = ctx.loadRealm(world).get()
		local anchors, _spawns, exclusions = ctx.rules.realmSites(plan)
		local routes, camps = 0, 0
		for _, camp in plan.camps do
			if camp.route ~= nil then
				routes += 1
			else
				camps += 1
			end
		end
		assert(routes == 1 and camps == 1, "one route and one camp in the plan")
		eq(#anchors, 1, "route camps give no anchor")
		eq(anchors[1].x, 0, "anchor x")
		local radius = anchors[1].radius
		assert(radius ~= nil and radius >= 90, "the anchor keeps the guard radius")
		local result = ctx.rules.selectCamps(anchors, exclusions, function(c)
			assert(
				ctx.rules.distance(c.fx, c.fz, 0, 0) >= radius + 13,
				"the site lies outside the guarded area"
			)
			return true, nil
		end)
		assert(result.placed > 0, "a camp is placed against the full exclusions")
	end
)

add(
	"realm houses: a LootContainer marker at the chest never blocks its house; another real chest still does",
	function(ctx)
		local function marker(x: number, z: number): any
			return {
				instance = {
					GetAttribute = function(_self: any, _key: string): any
						return nil
					end,
					GetChildren = function(_self: any): { any }
						return {}
					end,
				},
				position = { X = x, Y = 10, Z = z },
			}
		end
		local world: any = {
			lootContainers = function()
				return {}
			end,
			runStarts = function()
				return { marker(-900, 0) }
			end,
			enemyCamps = function()
				return { marker(0, 0) }
			end,
			patrolPoints = function()
				return {}
			end,
			freeExtractionPoints = function()
				return {}
			end,
			mapBounds = function()
				return nil
			end,
			spawnZones = function()
				return {}
			end,
		}
		local plan = ctx.loadRealm(world).get()
		local _anchors, spawns, realmExclusions = ctx.rules.realmSites(plan)
		local centre = ctx.data.stages.house.chest.centre
		for i, offset in { 0, 8, 16 } do
			local chest = { x = 400 + i * 1000, z = 0, id = "chest" .. i }
			local markers = { { tag = "LootContainer", x = chest.x - offset, z = chest.z } }
			local exclusions = table.clone(realmExclusions)
			for _, e in ctx.rules.markerExclusions(markers) do
				table.insert(exclusions, e)
			end
			table.insert(exclusions, { x = chest.x, z = chest.z, r = 6, kind = "chest", id = chest.id })
			local result = ctx.rules.selectHouses(
				{ chest },
				spawns,
				ctx.rules.houseExclusions(exclusions),
				centre,
				function()
					return true, nil
				end
			)
			assert(result.placed > 0, "a house is placed with its marker at offset " .. offset)
		end

		-- negative: another real chest inside the footprint still blocks (marker kinds are dropped, chests are not)
		local chest = { x = 1400, z = 0, id = "mine" }
		local exclusions = {
			{ x = chest.x, z = chest.z, r = 6, kind = "chest", id = chest.id },
			{ x = chest.x + 3, z = chest.z, r = 6, kind = "chest", id = "other" },
		}
		local blocked = ctx.rules.selectHouses(
			{ chest },
			spawns,
			ctx.rules.houseExclusions(exclusions),
			centre,
			function()
				return true, nil
			end
		)
		eq(blocked.placed, 0, "another chest in the footprint blocks")
		eq(blocked.skipped.chest, 1, "the reason is the chest")
		eq(#ctx.rules.houseExclusions(ctx.rules.markerExclusions({
			{ tag = "LootContainer", x = 0, z = 0 },
			{ tag = "RunStart", x = 1, z = 1 },
		})), 1, "only the chest marker is dropped")
	end
)

return cases
