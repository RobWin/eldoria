--!strict
-- Tests of the wildlife modules: clips (parity with wildlife_motion.py), behaviour, spawn rules and the model library
-- on Lune's Roblox Instances with a fake asset. No Studio execution: Humanoid movement, physics and rendering are not
-- covered. Subject: clips, brain, rules, manifest, loadLibrary(), loadFigures(), roblox, pose, read.
type Case = { name: string, run: (any) -> () }

local expected = require("./WildlifeClipsExpected")

local function check(condition: any, message: string)
	assert(condition, message)
end

local function newBrain(s: any, species: string, valid: ((any, any) -> boolean)?): (any, any)
	local world = { time = 0, roll = 0.5 }
	local brain = s.brain.new(species, { x = 0, z = 0 }, {
		now = function()
			return world.time
		end,
		random = function()
			return world.roll
		end,
		valid = valid or function()
			return true
		end,
	})
	return brain, world
end

local function flat(material: string?, open: boolean?): any
	return {
		surfaceAt = function(_x: number, _z: number)
			return 5, material or "Grass"
		end,
		open = function()
			return open ~= false
		end,
	}
end

local function sequence(): () -> number
	local n = 0
	return function()
		n += 1
		return (n * 0.6180339887) % 1
	end
end

-- The uploaded asset: MeshParts named after the manifest, in metres, turned half around, plus a script.
local function fakeAsset(s: any, entry: any, broken: string?): any
	local Instance, Vector3, CFrame = s.roblox.Instance, s.roblox.Vector3, s.roblox.CFrame
	local asset = Instance.new("Model")
	for _, part in entry.parts do
		if broken == "missing" and part.name == "Head" then
			continue
		end
		local mesh = Instance.new("MeshPart")
		mesh.Name = `{entry.meshPrefix}__{part.name}`
		mesh.Size = Vector3.new(0.28, 0.56, 0.84)
		local c = part.center
		local shift = if broken == "stale" and part.name == "Head" then 2 else 0
		mesh.CFrame = CFrame.new(-c.X * 0.28, (c.Y + shift) * 0.28, -c.Z * 0.28)
			* CFrame.Angles(0, math.pi, 0)
		mesh.Parent = asset
	end
	Instance.new("Script").Parent = asset
	return asset
end

local function startLibrary(s: any, ids: { [string]: number }, broken: string?): (any, any, any, { string })
	local library, figures = s.loadLibrary(), s.loadFigures()
	local manifest = {}
	for species, entry in s.manifest do
		local copy = table.clone(entry)
		copy.assetId = ids[species] or 0
		manifest[species] = copy
	end
	local assets = s.roblox.Instance.new("Folder")
	local warnings: { string } = {}
	library.start({
		manifest = manifest,
		figures = figures,
		assets = assets,
		loadAsset = function(id: number): any
			for _, entry in manifest do
				if entry.assetId == id then
					return fakeAsset(s, entry, broken)
				end
			end
			error("unknown asset")
		end,
		spawn = function(fn: () -> ())
			local ok, err = coroutine.resume(coroutine.create(fn))
			assert(ok, err)
		end,
		wait = function(_seconds: number) end,
		warn = function(message: string)
			table.insert(warnings, message)
		end,
	})
	return library, figures, assets:FindFirstChild("Creatures"), warnings
end

local cases: { Case } = {
	{
		name = "wildlife clips: parity with wildlife_motion.py",
		run = function(s)
			local seen = 0
			for _, row in expected :: any do
				local species, name, t, duration, travel, want =
					row[1], row[2], row[3], row[4], row[5], row[6]
				local clip = s.clips.CLIPS[species][name]
				check(clip, `{species}/{name} missing`)
				check(
					math.abs(clip.duration - duration) < 1e-9 and math.abs(clip.travel - travel) < 1e-9,
					`{species}/{name}: duration or travel`
				)
				local pose, root = clip.sample(t)
				local got = {}
				for _, joint in s.clips.JOINTS do
					for axis = 1, 3 do
						table.insert(got, pose[joint][axis])
					end
				end
				for _, key in { "pitch", "yaw", "roll", "lift" } do
					table.insert(got, (root :: any)[key])
				end
				check(#got == #want, "width")
				for i, value in want do
					check(
						math.abs(got[i] - value) < 0.003,
						`{species}/{name} t={t} #{i}: {got[i]} != {value}`
					)
				end
				seen += 1
			end
			check(seen == 80, "10 clips x 8 samples")
		end,
	},
	{
		name = "wildlife clips: joints are the quad joints, states pick clips the manifest has offsets for",
		run = function(s)
			for i, joint in s.clips.JOINTS do
				check(s.pose.QuadJoints[i + 1] == joint, "joint order " .. joint)
			end
			for _, species in s.rules.SPECIES do
				for _, state in { "idle", "graze", "walk", "alert", "flee" } do
					for _, moving in { true, false } do
						local name = s.clips.ClipFor(species, state, moving)
						check(s.clips.CLIPS[species][name], `{species}/{state}: clip {name}`)
						check(s.manifest[species].ground[name], `{species}: no ground offsets for {name}`)
						check((s.clips.CLIPS[species][name].travel > 0) == moving, `{species}/{name}: gait`)
					end
				end
			end
			check(s.clips.ClipFor("Deer", nil, false) == "idle", "unknown state")
			check(s.clips.Offset({ 0, 1, 2, 3 }, 0.125) == 0.5, "interpolated")
			check(s.clips.Offset({ 0, 1, 2, 3 }, 0.875) == 1.5, "wraps")
			check(s.clips.Offset({}, 0.5) == 0, "empty")
		end,
	},
	{
		name = "wildlife brain: idles, grazes, walks to a goal and returns to idle",
		run = function(s)
			local brain, world = newBrain(s, "Deer")
			local here = { x = 0, z = 0 }
			check(brain:step(here, nil) == "idle", "starts idle")
			world.time, world.roll = 6, 0.2
			check(brain:step(here, nil) == "graze", "grazes")
			world.time, world.roll = 30, 0.6
			local state, goal, speed = brain:step(here, nil)
			check(state == "walk" and goal and speed == s.brain.SPECIES.Deer.walk, "walks")
			check(brain:step(goal, nil) == "idle", "arrived")
		end,
	},
	{
		name = "wildlife brain: alert, flight away from the threat, calm again far away",
		run = function(s)
			local brain, world = newBrain(s, "Deer")
			local here = { x = 0, z = 0 }
			local state, goal = brain:step(here, { x = 35, z = 0 })
			check(state == "alert" and goal == nil, "watches")
			world.time = 5
			local state2, goal2, speed = brain:step(here, { x = 35, z = 0 })
			check(state2 == "flee" and goal2.x < -20 and speed == s.brain.SPECIES.Deer.run, "leaves")
			world.time = 6
			check(brain:step({ x = -90, z = 0 }, { x = 35, z = 0 }) == "flee", "minimum flight")
			world.time = 9
			check(brain:step({ x = -90, z = 0 }, { x = 35, z = 0 }) == "idle", "safe")
			check(brain.home.x == -90, "stays where it fled to")

			local close = newBrain(s, "Rabbit")
			check(close:step(here, { x = 0, z = 10 }) == "flee", "too close: at once")
			local herd = newBrain(s, "Deer")
			herd:alarm({ x = 50, z = 0 })
			local alarmed, away = herd:step(here, nil)
			check(alarmed == "flee" and away.x < 0, "herd alarm")
		end,
	},
	{
		name = "wildlife brain: a blocked way turns the flight; a stuck animal picks a new goal",
		run = function(s)
			local brain = newBrain(s, "Deer", function(_from, to)
				return to.z > 5
			end)
			local state, goal = brain:step({ x = 0, z = 0 }, { x = 10, z = 0 })
			check(state == "flee" and goal.z > 5, "turned")
			local walled, world = newBrain(s, "Deer", function()
				return false
			end)
			local shut, none = walled:step({ x = 0, z = 0 }, { x = 10, z = 0 })
			check(shut == "flee" and none == nil, "nowhere to go: stands")
			world.time = 1
			walled:step({ x = 0, z = 0 }, nil)
		end,
	},
	{
		name = "wildlife rules: ring, herd size, caps, roles",
		run = function(s)
			local rules = s.rules
			check(rules.allowedRole("sandbox") and rules.allowedRole("realm"), "allowed")
			check(not rules.allowedRole("hub") and not rules.allowedRole(nil), "never the hub")
			local player = { x = 0, z = 0 }
			local plan = rules.plan(player, { player }, {}, rules.SPECIES, sequence(), flat())
			check(plan and #plan.spots >= 1 and #plan.spots <= 4, "a herd")
			for _, spot in plan.spots do
				local d = math.sqrt(spot.x ^ 2 + spot.z ^ 2)
				check(d >= rules.RING_MIN and d <= rules.RING_MAX and spot.y == 5, "in the ring")
			end
			local function count(n: number, at: number): { any }
				local out = {}
				for i = 1, n do
					out[i] = { x = at, z = 0 }
				end
				return out
			end
			check(
				rules.plan(player, { player }, count(6, 100), rules.SPECIES, sequence(), flat()) == nil,
				"per player"
			)
			local last = rules.plan(player, { player }, count(5, 100), rules.SPECIES, sequence(), flat())
			check(last and #last.spots == 1, "the rest of the room")
			check(
				rules.plan(player, { player }, count(24, 5000), rules.SPECIES, sequence(), flat()) == nil,
				"total"
			)
			check(rules.plan(player, { player }, {}, {}, sequence(), flat()) == nil, "no models")
			-- another player near the whole ring: nothing spawns next to him
			local crowd = { player }
			for x = -240, 240, 60 do
				for z = -240, 240, 60 do
					table.insert(crowd, { x = x, z = z })
				end
			end
			check(
				rules.plan(player, crowd, {}, rules.SPECIES, sequence(), flat()) == nil,
				"not beside players"
			)
		end,
	},
	{
		name = "wildlife rules: only natural dry open ground",
		run = function(s)
			local rules = s.rules
			check(rules.standable(flat(), 0, 0) == 5, "grass")
			for _, material in { "Water", "Cobblestone", "WoodPlanks", "Concrete" } do
				check(rules.standable(flat(material), 0, 0) == nil, material)
				check(
					not rules.walkable(flat(material), { x = 0, z = 0 }, { x = 20, z = 0 }),
					"path " .. material
				)
			end
			check(rules.standable(flat("Grass", false), 0, 0) == nil, "under a roof")
			local river = flat()
			river.surfaceAt = function(x: number, _z: number)
				return 5, if x > 8 and x < 14 then "Water" else "Grass"
			end
			check(not rules.walkable(river, { x = 0, z = 0 }, { x = 30, z = 0 }), "no crossing of water")
		end,
	},
	{
		name = "wildlife library: assembles the quad rig at manifest size and pose",
		run = function(s)
			local library, figures, creatures, warnings =
				startLibrary(s, { Deer = 11, RoeDeer = 12, Rabbit = 13, Wolf = 14 })
			check(#warnings == 0, table.concat(warnings, "; "))
			check(figures.settled("Wolf"), "wolf settled")
			for _, species in library.SPECIES do
				local entry = s.manifest[species]
				local model = creatures:FindFirstChild(species .. "_Default")
				check(model and library.isBuilt(species), species)
				local wolf = species == "Wolf"
				check(
					model:GetAttribute("Source") == (if wolf then "FigureLibrary" else "WildlifeLibrary"),
					"source"
				)
				check(model:GetAttribute("ReviewStatus") == "Approved", "approved")
				check(
					model:GetAttribute("RigKind") == "Quad" and model:GetAttribute("RigStyle") == "Parts",
					"rig"
				)
				local humanoid = model:FindFirstChildOfClass("Humanoid")
				check(humanoid:FindFirstChildOfClass("Animator"), "animator")
				check(humanoid.BreakJointsOnDeath == false, "joints hold")
				check(
					math.abs(humanoid.HipHeight - (entry.hipHeight - entry.rootSize.Y / 2)) < 1e-4,
					"hip height"
				)
				for i, part in entry.parts do
					local mesh = model:FindFirstChild("Mesh_" .. part.name)
					check(
						(mesh.CFrame.Position - part.center).Magnitude < 1e-3,
						`{species} {part.name}: position`
					)
					check((mesh.Size - s.roblox.Vector3.new(1, 2, 3)).Magnitude < 1e-2, "scaled to studs")
					check(mesh.CFrame.LookVector.Z < -0.99, "turned to forward -Z")
					check(
						mesh.CanQuery == wolf and mesh.CanCollide == (wolf and part.name == "Torso"),
						"blocking"
					)
					local motor = model:FindFirstChild(part.motor, true)
					check(motor and motor:IsA("Motor6D"), `{species}: motor {part.motor} found by name`)
					check((motor.Part0.CFrame * motor.C0).Position:FuzzyEq(part.pivot, 1e-3), "pivot")
					check((motor.Part1.CFrame * motor.C1).Position:FuzzyEq(part.pivot, 1e-3), "pivot child")
					check(motor.Name == s.pose.QuadJoints[i], "joint names of CreaturePose")
				end
				local root = model:FindFirstChild("HumanoidRootPart")
				check(root.CanCollide == false and root.CanQuery == wolf, "root")
				check(library.spawnModel(species) ~= model, "a clone")
			end
		end,
	},
	{
		name = "wildlife library: no id or a broken asset skips the species, warns once and settles the wolf",
		run = function(s)
			local library, figures, creatures, warnings = startLibrary(s, {})
			check(#warnings == 4 and #creatures:GetChildren() == 0, "four warnings")
			check(figures.settled("Wolf") and not library.isBuilt("Deer"), "settled, nothing built")
			check(library.spawnModel("Deer") == nil, "no model")
			for _, mode in { "missing", "stale" } do
				local broken, f, folder, said = startLibrary(s, { Wolf = 14 }, mode)
				check(not broken.isBuilt("Wolf") and f.settled("Wolf"), mode)
				check(folder:FindFirstChild("Wolf_Default") == nil, mode .. ": nothing published")
				check(#said == 4, mode .. ": one warning per species")
			end
		end,
	},
	{
		name = "wildlife: a quad corpse rolls onto its side, a biped still falls backwards",
		run = function(s)
			local figures = s.loadFigures()
			local CFrame, Vector3 = s.roblox.CFrame, s.roblox.Vector3
			local root = CFrame.new(10, 4, -3) * CFrame.Angles(0, 1, 0)
			local side = figures.toppleFrame(root, 2, 3, "Quad")
			local forward = root:VectorToWorldSpace(Vector3.new(0, 0, -1))
			check((side:VectorToWorldSpace(Vector3.new(0, 0, -1)) - forward).Magnitude < 1e-3, "heading kept")
			check(math.abs(side:VectorToWorldSpace(Vector3.new(0, 1, 0)).Y) < 1e-3, "on its side")
			local biped = figures.toppleFrame(root, 2, 3, "Biped")
			check(biped:FuzzyEq(figures.toppleFrame(root, 2, 3), 1e-4), "biped default")
		end,
	},
	{
		name = "wildlife: wiring (own folder, server-owned, hub excluded, started before the first spawn round)",
		run = function(s)
			local server = s.read("src/server/Wildlife.server.luau")
			check(string.find(server, 'folder.Name = "Wildlife"', 1, true), "own folder")
			check(not string.find(server, "workspace.Enemies =", 1, true), "never the enemy folder")
			check(string.find(server, "Rules.allowedRole(placeBoot.role)", 1, true), "role gate")
			check(string.find(server, "root.SetNetworkOwner, root, nil", 1, true), "server owned")
			local main = s.read("src/server/EldoriaServer.server.luau")
			local started = string.find(main, "require(script.Parent.WildlifeLibrary).start()", 1, true)
			local loop = string.find(main, "FigureLibrary.settled(def[1].Template)", 1, true)
			check(started and loop and started < loop, "wolf registered first")
		end,
	},
}

return cases
