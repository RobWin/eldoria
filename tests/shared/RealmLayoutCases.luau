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
		return o.starts or {}
	end
	function w.enemyCamps()
		return o.camps or {}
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
			local house, pier = {}, {}
			local boss = {
				instance = {
					GetAttribute = function(_self: any, name: string): any
						return name == "Boss"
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
			expect(s.loadWorld(nil, 88476492267325).mapBounds() == nil, "hub")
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
			local tool = s.read("tools/studio/realm-layout-bake.luau")
			local runningAt = string.find(tool, "if RunService:IsRunning() then", 1, true)
			local roleAt =
				string.find(tool, 'PlaceConfig.role(game.PlaceId, game.GameId) ~= "realm"', 1, true)
			local folderAt = string.find(tool, 'if workspace:FindFirstChild("RunLayout") then', 1, true)
			local firstNew = string.find(tool, "Instance.new", 1, true)
			expect(runningAt and roleAt and folderAt and firstNew, "guards present")
			expect(runningAt < firstNew and roleAt < firstNew and folderAt < firstNew, "guards first")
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
}

return cases
