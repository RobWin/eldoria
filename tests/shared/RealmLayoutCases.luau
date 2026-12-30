--!strict
-- Tests for src/server/RealmLayout.luau: the real module and the real RealmPlan over a fake RealmWorld and
-- ground probe, plus a source guard for the bake tool. No Studio execution.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string?)
	assert(condition, message or "expectation failed")
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function marker(x: number, z: number, extra: any?): any
	local out: any = { instance = extra or {}, position = { X = x, Y = 10, Z = z } }
	return out
end

-- An instance with a parent, attributes and children; enough for the guard lookup and the SpawnPoint parts.
local function node(name: string, parent: any?, attributes: { [string]: any }?, children: { any }?): any
	local out: any = { Name = name, Parent = parent }
	function out.GetChildren(_self: any): { any }
		return children or {}
	end
	function out.GetAttribute(_self: any, key: string): any
		return if attributes then attributes[key] else nil
	end
	return out
end

local function world(options: any?): any
	local o = options or {}
	local w: any = { reads = 0 }
	function w.lootContainers()
		w.reads += 1
		if o.broken then
			error("no tags")
		end
		return o.containers or {}
	end
	function w.runStarts()
		if o.brokenStarts then
			error("no starts")
		end
		return o.starts or {}
	end
	function w.enemyCamps()
		return o.camps or {}
	end
	function w.patrolPoints()
		return o.patrols or {}
	end
	function w.freeExtractionPoints()
		return o.extraction or {}
	end
	function w.mapBounds()
		return o.bounds
	end
	function w.spawnZones()
		return o.zones or {}
	end
	return w
end

local cases: { Case } = {
	{
		name = "realm layout: markers become one plan, read once, with the marker instances kept",
		run = function(s)
			local house, pier = node("House"), {}
			local boss = {
				instance = {
					GetAttribute = function(_self: any, name: string): any
						return if name == "Boss" then true else nil
					end,
					GetChildren = function(_self: any): { any }
						return {}
					end,
				},
				position = { X = 900, Y = 10, Z = 0 },
			}
			local w = world({
				containers = { marker(880, 0, house) },
				starts = { marker(0, 0) },
				camps = { boss },
				extraction = { { x = 1500, z = 0, position = { Y = 7 }, host = pier } },
			})
			local layout, log = s.load(w)
			local plan = layout.get()
			expect(layout.get() == plan and w.reads == 1, "memoised")
			expect(#plan.starts == 1 and plan.starts[1].x == 0)
			expect(#plan.camps == 1 and plan.camps[1].boss, "Boss attribute")
			expect(plan.camps[1].containers[1].instance == house, "container instance")
			local authored = nil
			for _, point in ipairs(plan.extraction) do
				authored = if point.authored then point else authored
			end
			expect(
				authored and authored.instance == pier and authored.y == 7,
				"authored point keeps its host"
			)
			expect(has(log.printed[1], "1 starts, 1 camps (1 boss)") and #log.printed == 1, "one summary")
			expect(#log.warned == #plan.problems, "each problem warned")
		end,
	},
	{
		name = "realm layout: containers belong to a guarded site by attribute, else by the nearest ancestor",
		run = function(s)
			local sites = node("Sites", node("_Landscape"))
			local wreck = node("Shipwreck_1", sites)
			local bandits = node("Bandit camp_1", sites)
			local inner = node("Shipwreck_1", bandits)
			local deep = node("Loot", node("Hull", wreck))
			local own = node("Loot", wreck, { GuardSite = "Bandit camp_1" })
			local empty = node("Loot", wreck, { GuardSite = "" })
			local typo = node("Loot", nil, { GuardSite = "Nowhere" })
			local nested = node("Loot", inner)
			local well = node("Loot", node("Well_1", sites))
			local bandit = node("Loot", bandits)
			local containers = {}
			for index, instance in ipairs({ deep, own, empty, typo, nested, well, bandit }) do
				table.insert(containers, marker(index * 5, 0, instance))
			end
			local layout, log = s.load(world({
				containers = containers,
				starts = { marker(-900, 0) },
				camps = {
					marker(0, 0, node("G1", nil, { GuardSite = "Shipwreck_1", GuardKind = "shipwreck" })),
					marker(
						500,
						0,
						node("G2", nil, { GuardSite = "Bandit camp_1", GuardKind = "bandit", Boss = true })
					),
					marker(2000, 0, node("Plain", nil, { GuardSite = "" })),
				},
			}))
			local plan = layout.get()
			expect(plan.guards[deep] == "Shipwreck_1", "ancestor, any depth")
			expect(plan.guards[own] == "Bandit camp_1", "the own attribute wins")
			expect(plan.guards[empty] == "Shipwreck_1", "an empty attribute is none")
			expect(plan.guards[typo] == "Nowhere", "explicit link without a camp stays locked")
			expect(plan.guards[nested] == "Shipwreck_1", "the first ancestor")
			expect(plan.guards[well] == nil, "a site without a guard camp is open")
			expect(plan.guards[bandit] == "Bandit camp_1")
			expect(#plan.camps == 3 and plan.camps[1].guard == nil, "plain camp first")
			local camp = plan.camps[3]
			expect(camp.guardKind == "bandit" and camp.boss and #camp.containers == 2, "bandit camp")
			local enemies = s.enemies.roster(plan.camps)[3]
			expect(enemies.guard == "Bandit camp_1" and enemies.enemies[1].boss.Name == "Bandit Captain")
			expect(#log.printed == 2 and has(log.printed[2], "2 guard camps with 5 linked containers"))
			expect(has(log.printed[2], "Shipwreck_1 (3)") and has(log.printed[2], "Bandit camp_1 (2)"))
		end,
	},
	{
		name = "realm layout: EnemyPatrol markers become ways in their order, camps carry their guarded area",
		run = function(s)
			local function point(x: number, name: string, attributes: { [string]: any }): any
				return marker(x, 0, node(name, nil, attributes))
			end
			local layout = s.load(world({
				starts = { marker(-900, 0) },
				camps = { marker(3000, 0, node("Camp", nil, { GuardRadius = 140 })) },
				patrols = {
					point(200, "C", { Route = "Road", Order = 3 }),
					point(0, "A", { Route = "Road", Order = 1, Loop = true }),
					point(100, "B", { Route = "Road", Order = 2 }),
					point(1500, "Lookout", { GuardKind = "goblin", Boss = true }),
				},
			}))
			local plan = layout.get()
			local routes: { [string]: any } = {}
			for _, camp in ipairs(plan.camps) do
				if camp.route then
					routes[camp.route] = camp
				else
					expect(camp.radius == 140, "GuardRadius")
				end
			end
			local road, lookout = routes.Road, routes.Lookout
			expect(#plan.camps == 3 and road and lookout, "two ways and the camp")
			expect(#road.round == 3 and road.loop, "one way, a loop when any point says so")
			for index, stop in ipairs(road.round) do
				expect(stop.x == (index - 1) * 100, "by Order")
			end
			expect(road.guardKind == "bandit" and not road.boss, "bandits unless told otherwise")
			expect(#lookout.round == 1 and lookout.boss, "without Route a marker is a post of its own")
			expect(lookout.guardKind == "goblin", "GuardKind")
			for index, group in ipairs(s.enemies.roster(plan.camps)) do
				local camp = plan.camps[index]
				if camp.route then
					expect(#group.enemies == 3, "a patrol is three")
				end
				for n, enemy in ipairs(group.enemies) do
					local post = enemy.post
					expect(post.group == index and post.index == n, "place in the group")
					expect(post.size == #group.enemies, "size of the group")
					expect(post.radius == camp.radius and post.round == camp.round, "post")
				end
			end
		end,
	},
	{
		name = "realm enemies: a camp is cleared by the death of its last enemy; a lone enemy is no camp",
		run = function(s)
			local cleared = s.enemies.campCleared
			expect(cleared({ group = 2, size = 3 }, { 1, 1, 3 }), "only other camps live")
			expect(not cleared({ group = 2, size = 3 }, { 1, 2 }), "a comrade lives")
			expect(not cleared({ group = 2, size = 1 }, {}), "alone")
			expect(not cleared(nil, {}), "no camp")
		end,
	},
	{
		name = "realm layout: SpawnZone centres are the fallback starts; start zones prefer the plan",
		run = function(s)
			local zones = { { x = 40, z = 50, radius = 100 } }
			local layout = s.load(world({ zones = zones }))
			local plan = layout.get()
			expect(#plan.starts == 1 and plan.starts[1].x == 40, "fallback")
			local out = layout.zones(plan, zones)
			expect(#out == 1 and out[1].x == 40 and out[1].z == 50 and out[1].radius == 0, "exact point")
			expect(layout.zones({ starts = {} }, zones) == zones, "no starts: the SpawnZones as before")
		end,
	},
	{
		name = "realm layout: the map of a realm place limits the computed extraction points",
		run = function(s)
			local bounds = { minX = -1600, maxX = 1600, minZ = -1600, maxZ = 1600 }
			local plan = s.load(world({ starts = { marker(1000, 0) }, bounds = bounds })).get()
			expect(#plan.extraction >= 2, "points " .. #plan.extraction)
			for _, point in ipairs(plan.extraction) do
				expect(math.abs(point.x) <= 1500 and math.abs(point.z) <= 1500, "on the map")
			end
			local humans = s.loadWorld(nil, 75514499572181).mapBounds()
			expect(humans and humans.maxX == 8000, "Humans realm")
			expect(s.loadWorld(nil, 139294693100935).mapBounds() == nil, "hub")
			expect(s.loadWorld(nil, 88476492267325).mapBounds() == nil, "old hub")
			expect(s.loadWorld(nil, 0).mapBounds() == nil, "sandbox or scratch file: no limit")
		end,
	},
	{
		name = "realm layout: an error gives one empty plan and a warning, never a throw",
		run = function(s)
			local w = world({ broken = true })
			local layout, log = s.load(w)
			local plan = layout.get()
			expect(#plan.starts == 0 and #plan.camps == 0 and #plan.extraction == 0)
			expect(#plan.problems == 0)
			expect(layout.get() == plan and w.reads == 1, "memoised, not retried")
			expect(#log.warned == 1 and has(log.warned[1], "no tags"), "warned once")
			expect(plan.unknownGuards == true, "guard links unknown")
			local anywhere = node("Loot", nil)
			expect(layout.guardOf(plan, anywhere) ~= nil, "every container counts as guarded")
		end,
	},
	{
		name = "realm layout: a failing plan build keeps guarded loot locked and unguarded loot open",
		run = function(s)
			local sites = node("Sites")
			local wreck = node("Shipwreck_1", sites)
			local guarded = node("Loot", wreck)
			local well = node("Loot", node("Well_1", sites))
			local layout, log = s.load(world({
				brokenStarts = true,
				containers = { marker(5, 0, guarded), marker(10, 0, well) },
				camps = { marker(0, 0, node("G1", nil, { GuardSite = "Shipwreck_1" })) },
			}))
			local plan = layout.get()
			expect(#plan.camps == 0 and #plan.starts == 0, "empty plan")
			expect(plan.unknownGuards ~= true, "the links were read")
			expect(layout.guardOf(plan, guarded) == "Shipwreck_1", "guarded stays guarded")
			expect(layout.guardOf(plan, well) == nil, "unguarded stays open")
			expect(#log.warned == 1 and has(log.warned[1], "no starts"), "warned once")
		end,
	},
	{
		name = "realm layout: a house without a marker is guarded by its site, a marker in it brings its guard along",
		run = function(s)
			local sites = node("Sites", node("_Landscape"))
			local bandits = node("Bandit camp_1", sites)
			local siteHouse = node("house", node("Houses", bandits))
			local selfSite = node("Hermit_1", sites)
			local village = node("Village")
			local markers = node("Markers", village)
			local plain, visited = node("house", village), node("house", village)
			local own = node("house", village, { GuardSite = "Hermit_1" })
			local beside = node("Loot", markers, { GuardSite = "Bandit camp_1" })
			local holding = node("house", village)
			local below = node("Loot", holding, { GuardSite = "Hermit_1" })
			local layout = s.load(world({
				containers = { marker(5, 0, beside), marker(9, 0, below) },
				starts = { marker(-900, 0) },
				camps = {
					marker(0, 0, node("G1", nil, { GuardSite = "Bandit camp_1" })),
					marker(500, 0, node("G2", nil, { GuardSite = "Hermit_1" })),
				},
			}))
			local plan = layout.get()
			local function inHouse(instance: any): boolean
				return instance == beside
			end
			local function nowhere(_instance: any): boolean
				return false
			end
			expect(layout.guardOfHouse(plan, siteHouse) == "Bandit camp_1", "ancestor, no marker needed")
			expect(layout.guardOfHouse(plan, siteHouse, nowhere) == "Bandit camp_1", "no marker inside")
			expect(layout.guardOfHouse(plan, siteHouse, inHouse) == "Bandit camp_1", "the same guard twice")
			expect(layout.guardOfHouse(plan, selfSite) == "Hermit_1", "the house itself is the site")
			expect(layout.guardOfHouse(plan, own) == "Hermit_1", "its own attribute")
			expect(layout.guardOfHouse(plan, visited, inHouse) == "Bandit camp_1", "marker by position")
			expect(layout.guardOfHouse(plan, holding, nowhere) == "Hermit_1", "marker below the house")
			expect(layout.guardOfHouse(plan, plain, nowhere) == nil, "an ordinary house is open")
			local mixed = layout.guardOfHouse(plan, holding, inHouse)
			expect(mixed ~= nil and mixed ~= "Hermit_1" and mixed ~= "Bandit camp_1", "two guards: locked")
			local broken = layout.guardOfHouse(plan, plain, function(_instance: any): boolean
				error("gone")
			end)
			expect(broken ~= nil and broken == mixed, "an error locks")
		end,
	},
	{
		name = "realm layout: houses stay locked after a failed build and with unreadable guard links",
		run = function(s)
			local bandits = node("Bandit camp_1", node("Sites"))
			local guarded, open = node("house", bandits), node("house", node("Village"))
			local layout = s.load(world({
				brokenStarts = true,
				camps = { marker(0, 0, node("G1", nil, { GuardSite = "Bandit camp_1" })) },
			}))
			local plan = layout.get()
			expect(#plan.camps == 0 and plan.sites["Bandit camp_1"], "failed build keeps the site ids")
			expect(layout.guardOfHouse(plan, guarded) == "Bandit camp_1", "guarded, and no camp can clear it")
			expect(layout.guardOfHouse(plan, open) == nil, "an ordinary house is open")

			layout = s.load(world({ broken = true }))
			plan = layout.get()
			expect(plan.unknownGuards == true)
			for _, house in ipairs({ guarded, open }) do
				local guard = layout.guardOfHouse(plan, house)
				expect(guard ~= nil and guard ~= "Bandit camp_1", "every house is locked")
			end
			plan = { starts = {}, camps = {}, extraction = {}, guards = {}, problems = {} }
			expect(layout.guardOfHouse(plan, open) ~= nil, "a plan without site ids locks too")
		end,
	},
	{
		name = "realm world: plan extraction points keep x, y and z and their host",
		run = function(s)
			local realmWorld = s.loadWorld({})
			local pier = {}
			local list: { any } = { { x = 1, y = 2, z = 3, instance = pier }, { x = 4, y = 5, z = 6 } }
			local out = realmWorld.planExtractionPoints(list)
			expect(#out == 2)
			expect(out[1].x == 1 and out[1].z == 3, "x and z")
			local at = out[1].position
			expect(at.X == 1 and at.Y == 2 and at.Z == 3, "position")
			expect(out[1].host == pier and out[2].host == nil, "host")
		end,
	},
	{
		name = "realm world: the prompt holder stands above its point, on the host or on the Terrain",
		run = function(s)
			local terrain, pier = {}, {}
			local realmWorld = s.loadWorld(terrain)
			local list: { any } = { { x = 1, y = 2, z = 3, instance = pier }, { x = 4, y = 5, z = 6 } }
			local points = realmWorld.planExtractionPoints(list)
			local hosted = realmWorld.promptHolder(points[1])
			expect(hosted.ClassName == "Attachment" and hosted.Parent == pier, "on the host")
			local free = realmWorld.promptHolder(points[2])
			expect(free.Parent == terrain, "no host: the Terrain")
			local at = free.WorldPosition
			expect(at.X == 4 and at.Z == 6 and at.Y > 5 and at.Y <= 10, "just above the point")
		end,
	},
	{
		name = "realm layout wiring: tags are read by RealmWorld, the bake tool only edits an unbaked realm",
		run = function(s)
			local realmWorld = s.read("src/server/RealmWorld.luau")
			expect(has(realmWorld, '"RunStart"') and has(realmWorld, '"EnemyCamp"'))
			expect(has(realmWorld, '"EnemyPatrol"'))
			local tool = s.read("tools/studio/realm-layout-bake.luau")
			local runningAt = string.find(tool, "if RunService:IsRunning() then", 1, true)
			local roleAt =
				string.find(tool, 'PlaceConfig.role(game.PlaceId, game.GameId) ~= "realm"', 1, true)
			local folderAt =
				string.find(tool, 'local existing = workspace:FindFirstChild("RunLayout")', 1, true)
			local refuseAt = string.find(tool, "workspace.RunLayout already holds", 1, true)
			local firstNew = string.find(tool, "Instance.new", 1, true)
			expect(runningAt and roleAt and folderAt and refuseAt and firstNew, "guards present")
			expect(runningAt < firstNew and roleAt < firstNew and folderAt < firstNew, "guards first")
			expect(folderAt < refuseAt and refuseAt < firstNew, "refuses before it writes")
			expect(has(tool, 'child:GetAttribute("GuardSite")'), "guard markers alone do not block it")
			expect(has(tool, 'existing or Instance.new("Folder")'), "their folder is reused")
			expect(
				has(tool, "if camp.guard == nil and camp.route == nil then"),
				"guard camps are not written twice"
			)
			expect(has(tool, "game.PlaceId ~= 0 and"), "an unsaved scratch file is allowed")
			for _, needle in ipairs({
				"CanCollide = false",
				"CanQuery = false",
				"Anchored = true",
				"Transparency = 1",
				'"RunStart"',
				'"EnemyCamp"',
				'"ExtractionPoint"',
				'"Free"',
				"if not point.authored then",
			}) do
				expect(has(tool, needle), needle)
			end
			for _, banned in ipairs({ "PublishAsync", "SavePlace", "DataStore", ":Destroy()" }) do
				expect(not has(tool, banned), "the tool never uses " .. banned)
			end
		end,
	},
	{
		name = "realm layout: SpawnPoint parts and mob attributes of a marker reach the roster",
		run = function(s)
			local function point(name: string, y: number, isPart: boolean): any
				return {
					Name = name,
					Position = { X = 3, Y = y, Z = 4 },
					IsA = function(_self: any, class: string): boolean
						return isPart and class == "BasePart"
					end,
				}
			end
			local high, low = point("SpawnPoint", 40, true), point("SpawnPoint", 20, true)
			local others = { point("Post", 1, true), point("SpawnPoint", 1, false) }
			local attributes = { GuardSite = "Tree", AggroRange = 30, WanderRadius = 0.5 }
			local camp = node("G", nil, attributes, { high, others[1], low, others[2] })
			local layout, log = s.load(world({
				containers = { marker(5, 0, node("Loot", nil, { GuardSite = "Tree" })) },
				starts = { marker(900, 0) },
				camps = { marker(0, 0, camp) },
			}))
			local enemies = s.enemies.roster(layout.get().camps)[1].enemies
			expect(#enemies == 2, "only the parts named SpawnPoint")
			expect(enemies[1].y == 20 and enemies[1].instance == low and enemies[1].authored == true)
			expect(enemies[2].y == 40 and enemies[2].instance == high, "sorted by height")
			expect(enemies[1].mob.AggroRange == 30 and enemies[1].mob.WanderRadius == nil)
			local warned = table.concat(log.warned, " | ")
			expect(has(warned, "attribute WanderRadius = 0.5 ignored"), warned)
		end,
	},
}

return cases
