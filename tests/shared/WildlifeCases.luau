--!strict
-- Tests of the wildlife modules: clips (parity with wildlife_motion.py), behaviour, spawn rules and the model library
-- on Lune's Roblox Instances with a fake asset. No Studio execution: Humanoid movement, physics and rendering are not
-- covered. Subject: clips, brain, rules, tame, navData, manifest, loadFloor(), loadLibrary(), loadFigures(), roblox, pose, read.
type Case = { name: string, run: (any) -> () }

local expected = require("./WildlifeClipsExpected")
local farmExpected = require("./WildlifeFarmClipsExpected")

local function check(condition: any, message: string)
	assert(condition, message)
end

local function newBrain(s: any, species: string, valid: ((any, any) -> boolean)?, wander: number?): (any, any)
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
	}, wander)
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
		local fur = Instance.new("SurfaceAppearance")
		fur.Name = "Fur"
		fur.Parent = mesh
		Instance.new("Attachment").Parent = mesh
		mesh.Parent = asset
	end
	Instance.new("Script").Parent = asset
	return asset
end

local function startLibrary(
	s: any,
	ids: { [string]: number },
	broken: string?,
	extra: { [string]: any }?
): (any, any, any, { string })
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
		physics = extra and extra.physics,
		players = extra and extra.players,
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

-- A fake workspace of axis-aligned solid boxes { x0, x1, y0, y1, z0, z1, material? }. Like the engine, a ray that
-- starts inside a box does not hit it.
local function boxWorld(s: any, boxes: { any }): any
	local Vector3 = s.roblox.Vector3
	local world = {}
	function world.Raycast(_self: any, origin: any, direction: any, _params: any): any
		local best: any = nil
		for _, box in boxes do
			local enter, leave, normal = -math.huge, math.huge, nil
			for axis, key in { "X", "Y", "Z" } do
				local lo, hi, o, d = box[axis * 2 - 1], box[axis * 2], origin[key], direction[key]
				if math.abs(d) < 1e-9 then
					if o <= lo or o >= hi then
						enter = math.huge
					end
				else
					local a, b = (lo - o) / d, (hi - o) / d
					if math.min(a, b) > enter then
						enter = math.min(a, b)
						normal = if axis == 2 then Vector3.new(0, -math.sign(d), 0) else Vector3.new(1, 0, 0)
					end
					leave = math.min(leave, math.max(a, b))
				end
			end
			if enter >= 0 and enter <= 1 and enter < leave and (best == nil or enter < best.t) then
				best = {
					t = enter,
					Position = origin + direction * enter,
					Normal = normal,
					Material = box[7] or s.roblox.Enum.Material.Slate,
				}
			end
		end
		return best
	end
	return world
end

local function floorOf(s: any, boxes: { any }): any
	return s.loadFloor(boxWorld(s, boxes)).new(function()
		return {}
	end)
end

local STARTLED = { "Pig", "Sheep", "Goat", "Cow", "Horse", "Hen", "Rooster", "Goose" }
local THINK = 0.2 -- Wildlife.server THINK_SECONDS
local ARRIVE = 2.5 -- WildlifeBrain

local function span(a: any, b: any): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

local function segmentDistance(p: any, a: any, b: any): number
	local best = math.huge
	for i = 0, 40 do
		best = math.min(best, span(p, { x = a.x + (b.x - a.x) * i / 40, z = a.z + (b.z - a.z) * i / 40 }))
	end
	return best
end

-- Plays one startle: the animal walks straight to its goal at the brain's speed, one think every THINK seconds.
-- Returns nil when it does not start, else { seconds, studs, legs = { { from, to, studs } }, at, brain, world }.
local function runStartled(s: any, species: string, wander: number, from: any, player: any, valid: any?): any
	local brain, world = newBrain(s, species, valid, wander)
	world.roll = (math.abs(from.x) * 0.37 + math.abs(player.z) * 0.61) % 1
	local at = { x = from.x, z = from.z }
	local first = { x = player.x, z = player.z, fast = true }
	local state, goal, speed = brain:step(at, nil, { first })
	if state ~= "startle" then
		return nil
	end
	local out: any = { seconds = 0, studs = 0, legs = {}, brain = brain, world = world, home = brain.home }
	while state == "startle" do
		if #out.legs == 0 or out.legs[#out.legs].to ~= goal then
			table.insert(out.legs, { from = at, to = goal, studs = 0 })
		end
		local left = span(at, goal)
		local step = math.min(left, speed * THINK)
		at = { x = at.x + (goal.x - at.x) / left * step, z = at.z + (goal.z - at.z) / left * step }
		out.legs[#out.legs].studs += step
		out.studs += step
		world.time += THINK
		out.seconds += THINK
		check(out.seconds < 20, species .. ": the run ends")
		state, goal, speed = brain:step(at, nil, { { x = player.x, z = player.z, fast = false } })
	end
	check(brain.state == "idle" and goal == nil, species .. ": calm after the run")
	out.at = at
	return out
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
				if row[7] then -- the pounce contact and the death hold time
					local marks = if name == "pounce" then s.clips.POUNCE_CONTACT else s.clips.DEATH_HOLD
					check(math.abs(marks[species] - row[7]) < 1e-9, `{species}/{name}: mark`)
				end
				seen += 1
			end
			check(seen == 512, "64 clips x 8 samples")
		end,
	},
	{
		name = "wildlife clips: the wolf's pounce opens the jaw and snaps it shut at the contact",
		run = function(s)
			local pounce = s.clips.CLIPS.Wolf.pounce
			local contact = s.clips.POUNCE_CONTACT.Wolf
			local spring = pounce.sample(0.27).Jaw[1]
			check(spring <= -20, `open in the spring: {spring}`)
			check(pounce.sample(contact - 0.05).Jaw[1] < -5, "still open just before the contact")
			check(math.abs(pounce.sample(contact).Jaw[1]) < 1e-9, "shut at the contact")
		end,
	},
	{
		name = "wildlife clips: parity of the SampleQuad and bird clips with their Python sources",
		run = function(s)
			local seen = 0
			for _, row in farmExpected :: any do
				local species, name, t, duration, travel, want =
					row[1], row[2], row[3], row[4], row[5], row[6]
				local clip = s.clips.CLIPS[species][name]
				check(clip, `{species}/{name} missing`)
				check(math.abs(clip.duration - duration) < 1e-6, `{species}/{name}: duration`)
				check(math.abs(clip.travel - travel) < 1e-6, `{species}/{name}: travel {clip.travel}`)
				local pose, root = clip.sample(t)
				local got = {}
				for _, joint in
					if s.manifest[species].rigKind == "Bird" then s.clips.BIRD_JOINTS else s.clips.JOINTS
				do
					for axis = 1, 3 do
						table.insert(got, pose[joint][axis])
					end
				end
				for _, key in { "pitch", "yaw", "roll", "lift" } do
					table.insert(got, (root :: any)[key])
				end
				check(#got == #want, "width")
				for i, value in want do
					-- sample_quad rounds to 0.01 degrees
					check(
						math.abs(got[i] - value) < 0.0061,
						`{species}/{name} t={t} #{i}: {got[i]} != {value}`
					)
				end
				seen += 1
			end
			check(seen == 216, "6 x 2 quad and 3 x 5 bird clips x 8 samples")
		end,
	},
	{
		name = "wildlife clips: every species poses every joint, closes its loops and has ground offsets",
		run = function(s)
			for _, species in s.loadLibrary().SPECIES do
				local entry, clips = s.manifest[species], s.clips.CLIPS[species]
				check(entry and clips, species)
				check(entry.rigKind == "Quad" or entry.rigKind == "Bird", "rig kind")
				check(
					#entry.parts
						== (if entry.rigKind == "Bird" then 10 elseif species == "Wolf" then 13 else 12),
					"parts"
				)
				for _, state in { "idle", "graze", "walk", "flap" } do
					for _, moving in { true, false } do
						check(clips[s.clips.ClipFor(species, state, moving)], `{species}/{state}`)
					end
				end
				for name, clip in clips do
					local ground = entry.ground[name]
					check(ground and #ground.offsets == 64, `{species}/{name}: ground`)
					local loops = clip.duration / ground.duration
					check(math.abs(loops - math.round(loops)) < 1e-3, `{species}/{name}: whole ground loops`)
					local first, last = clip.sample(0), clip.sample(clip.duration)
					for _, part in entry.parts do
						if part.motor ~= "Root" then
							check(first[part.motor], `{species}/{name}: {part.motor} not posed`)
							for axis = 1, 3 do
								check(
									math.abs(first[part.motor][axis] - last[part.motor][axis]) < 1e-3,
									`{species}/{name}: {part.motor} does not close`
								)
							end
						end
					end
				end
			end
			check(s.clips.ClipFor("Hen", "graze", false) == "peck", "pecks")
			check(s.clips.ClipFor("Hen", "flap", false) == "flap", "flaps")
			check(s.clips.ClipFor("Cow", "graze", false) == "graze", "cows graze")
			check(s.clips.ClipFor("Cow", "rest", false) == "rest", "cows rest")
			check(s.clips.ClipFor("Cow", "walk", true) == "stroll", "cows stroll")
			for species in s.brain.TAME do
				local moving = s.clips.ClipFor(species, "startle", true)
				check(
					(moving == "run") == (table.find(STARTLED, species) ~= nil),
					species .. ": startled clip"
				)
				check(
					s.clips.ClipFor(species, "startle", false) == "idle",
					species .. ": never runs on the spot"
				)
				check(s.clips.Pick(species, "startle", true, {}, sequence()) == moving, species .. ": picked")
			end
			check(
				s.clips.ClipFor("Wolf", "startle", true) == "stroll",
				"the wolf never enters its run this way"
			)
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
		name = "wildlife clips: picking varies idle, plays one lying clip per rest and follows state changes at once",
		run = function(s)
			local function generator(seed: number): () -> number
				local n = seed
				return function(): number
					n = (n * 16807) % 2147483647
					return n / 2147483647
				end
			end
			for _, species in { "Deer", "RoeDeer", "Rabbit", "Wolf", "Pig", "Sheep", "Goat", "Cow", "Horse" } do
				local plan = s.clips.PLANS[species]
				local clips = s.clips.CLIPS[species]
				local lying: { [string]: boolean } = {}
				for _, name in plan.lying do
					lying[name] = true
				end
				local session, random = {}, generator(7)
				local seenIdle: { [string]: boolean } = {}
				local last = nil
				for _ = 1, 300 do
					local name = s.clips.Pick(species, "idle", false, session, random)
					check(clips[name] and clips[name].travel == 0, `{species}: idle clip {name}`)
					check(not lying[name], "idle never lies down")
					check(
						not (last and table.find(plan.idleExtra, name) and last == name),
						"a variation never repeats"
					)
					last = name
					seenIdle[name] = true
				end
				check(seenIdle.idle, species .. ": base idle")
				for _, extra in plan.idleExtra do
					check(seenIdle[extra], `{species}: variation {extra}`)
					check(clips[extra].duration < 3.01, `{species}: variation {extra} is short`)
				end
				for round = 1, 40 do
					local rest, rrandom = {}, generator(round)
					local first = s.clips.Pick(species, "rest", false, rest, rrandom)
					check(lying[first] or #plan.lying == 0, `{species}: a rest starts lying ({first})`)
					for _ = 1, 60 do
						local name = s.clips.Pick(species, "rest", false, rest, rrandom)
						check(clips[name] and not lying[name], `{species}: one lying clip per rest ({name})`)
					end
				end
				local covered: { [string]: boolean } = {}
				local rest, rrandom = {}, generator(3)
				s.clips.Pick(species, "rest", false, rest, rrandom)
				for _ = 1, 200 do
					covered[s.clips.Pick(species, "rest", false, rest, rrandom)] = true
				end
				for _, name in plan.rest do
					check(covered[name], `{species}: standing rest clip {name} is used`)
				end
				-- leaving the rest and coming back lies down again
				local mid = {}
				local again = generator(11)
				s.clips.Pick(species, "rest", false, mid, again)
				check(s.clips.Pick(species, "graze", false, mid, again) == plan.graze[1], "graze at once")
				local again2 = s.clips.Pick(species, "rest", false, mid, again)
				check(lying[again2] or #plan.lying == 0, "a new rest lies down again")
				check(
					s.clips.Pick(species, "rest", true, mid, again) == s.clips.ClipFor(species, "rest", true),
					"moving uses the gait"
				)
				-- same generator, same choices
				local a, b = {}, {}
				local ra, rb = generator(5), generator(5)
				for _ = 1, 30 do
					check(
						s.clips.Pick(species, "rest", false, a, ra)
							== s.clips.Pick(species, "rest", false, b, rb),
						"deterministic"
					)
				end
			end
			check(s.clips.Pick("Hen", "rest", false, {}, generator(1)) == "idle", "a bird has no rest pose")
			check(s.clips.Pick("Hen", "graze", false, {}, generator(1)) == "peck", "a bird pecks")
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
		name = "wildlife brain: idles 2-5 s, grazes at least as long as its graze clip, rests longer than its lying clip",
		run = function(s)
			local idle = newBrain(s, "Deer")
			check(idle.duration >= 2 and idle.duration <= 5, "idle 2-5 s")
			for _, species in { "Deer", "RoeDeer", "Rabbit" } do
				local stats = s.brain.SPECIES[species]
				local graze, rest = s.clips.GRAZE_SECONDS[species], s.clips.REST_SECONDS[species]
				check(stats.graze[1] >= graze, `{species}: graze {stats.graze[1]} < clip {graze}`)
				check(stats.rest[1] > rest, `{species}: rest {stats.rest[1]} <= clip {rest}`)
			end
			for species, stats in s.brain.TAME do
				if stats.rest and s.clips.GRAZE_SECONDS[species] then
					check(
						stats.graze[1] >= s.clips.GRAZE_SECONDS[species],
						`{species}: graze shorter than its clip`
					)
					check(
						stats.rest[1] > s.clips.REST_SECONDS[species],
						`{species}: rest shorter than its clips`
					)
				elseif not stats.rest then
					check(s.manifest[species].rigKind == "Bird", species .. ": only birds never rest")
				end
			end
			check(s.brain.SPECIES.Deer.graze[1] >= 9, "deer graze at least 9 s")
			check(s.brain.SPECIES.Deer.rest[1] > 14, "deer rest longer than the 14 s lie")
			local here = { x = 0, z = 0 }
			for roll, state in { [0.2] = "graze", [0.4] = "rest" } do
				local brain, world = newBrain(s, "Deer")
				world.time, world.roll = 6, roll
				check(brain:step(here, nil) == state, "enters " .. state)
				check(brain.duration >= (if state == "graze" then 9 else 14), state .. " duration")
			end
		end,
	},
	{
		name = "wildlife brain: idle, graze and rest follow each other; birds never rest",
		run = function(s)
			local brain, world = newBrain(s, "Deer")
			local here = { x = 0, z = 0 }
			world.time, world.roll = 6, 0.4
			check(brain:step(here, nil) == "rest", "idle -> rest")
			world.time += 40
			world.roll = 0.5
			check(brain:step(here, nil) == "idle", "rest -> idle")
			world.time += 6
			world.roll = 0.1
			check(brain:step(here, nil) == "graze", "idle -> graze")
			world.time += 40
			world.roll = 0.2
			check(brain:step(here, nil) == "rest", "graze -> rest")
			local hen, hw = newBrain(s, "Hen", nil, 6)
			for i = 1, 200 do
				hw.time += 6
				hw.roll = (i * 0.137) % 1
				check(hen:step(here, nil) ~= "rest", "a bird never rests")
			end
		end,
	},
	{
		name = "wildlife brain: a threat or alarm ends graze and rest at once; tame animals ignore both",
		run = function(s)
			local here = { x = 0, z = 0 }
			for _, state in { "graze", "rest" } do
				local roll = if state == "graze" then 0.2 else 0.4
				for _, species in { "Deer", "RoeDeer", "Rabbit" } do
					local alert, world = newBrain(s, species)
					world.time, world.roll = 6, roll
					check(alert:step(here, nil) == state, `{species}: {state}`)
					world.time += 1
					local stats = s.brain.SPECIES[species]
					check(
						alert:step(here, { x = stats.alert - 1, z = 0 }) == "alert",
						`{species}: {state} -> alert`
					)
					local close, cworld = newBrain(s, species)
					cworld.time, cworld.roll = 6, roll
					check(close:step(here, nil) == state, `{species}: {state} again`)
					check(
						close:step(here, { x = stats.flee - 1, z = 0 }) == "flee",
						`{species}: {state} -> flee`
					)
					local herd, hworld = newBrain(s, species)
					hworld.time, hworld.roll = 6, roll
					check(herd:step(here, nil) == state, `{species}: {state} before the alarm`)
					herd:alarm({ x = 30, z = 0 })
					check(herd:step(here, nil) == "flee", `{species}: {state} -> flee by alarm`)
				end
				local tame, tworld = newBrain(s, "Deer", nil, 6)
				tworld.time, tworld.roll = 6, roll
				check(tame:step(here, nil) == state, "tame " .. state)
				tame:alarm({ x = 1, z = 0 })
				tworld.time += 1
				check(tame:step(here, { x = 1, z = 0 }) == state, "tame: stays in " .. state)
			end
		end,
	},
	{
		name = "wildlife brain: a tame animal ignores threats, alarms and calm players and stays around its home",
		run = function(s)
			for species in s.brain.TAME do
				local brain, world = newBrain(s, species, nil, 6)
				local seed = 1
				local function random(): number
					seed = (seed * 16807) % 2147483647
					return seed / 2147483647
				end
				local at = { x = 0, z = 0 }
				local seen: { [string]: boolean } = {}
				for i = 1, 400 do
					world.time += 1
					world.roll = random()
					if i % 50 == 0 then
						brain:alarm({ x = 1, z = 0 })
					end
					local close = { x = at.x + 1, z = at.z, fast = false }
					local state, goal, speed = brain:step(at, close, { close })
					seen[state] = true
					check(speed == s.brain.TAME[species].walk, "walks only")
					if goal then
						check(math.sqrt(goal.x ^ 2 + goal.z ^ 2) <= 6 + 1e-6, "inside the wander radius")
						at = goal
					end
				end
				check(brain.home.x == 0 and brain.home.z == 0, "home never moves")
				check(seen.idle and seen.graze and seen.walk, species .. ": idles, grazes, walks")
				check(
					(seen.rest == true) == (s.manifest[species].rigKind == "Quad"),
					species .. ": quadrupeds rest, birds do not"
				)
				check(
					not seen.flee and not seen.alert and not seen.startle,
					species .. ": a walking player beside it, a threat and an alarm change nothing"
				)
				check((seen.flap == true) == (s.manifest[species].rigKind == "Bird"), species .. ": flaps")
			end
		end,
	},
	{
		name = "wildlife startle: run numbers fit the clips, the disc and the blockers",
		run = function(s)
			local ids = {}
			for i, species in s.loadLibrary().SPECIES do
				ids[species] = 10 + i
			end
			local library = startLibrary(s, ids)
			for species, stats in s.brain.TAME do
				local startle = stats.startle
				check((startle ~= nil) == (table.find(STARTLED, species) ~= nil), species .. ": who startles")
				if not startle then
					continue
				end
				local clip = s.clips.CLIPS[species].run
				check(math.abs(clip.travel - startle.stride) < 1e-9, species .. ": stride = clip travel")
				-- EldoriaWildlifeAnim MAX_RATE = 2: a faster animal would slide
				local rate = startle.run * clip.duration / clip.travel
				check(rate <= 2 and rate > 0.9, `{species}: playback rate {rate}`)
				check(startle.run > 1.5 * stats.walk, species .. ": clearly faster than its walk")
				check(
					startle.stride + ARRIVE <= s.tame.SHOWCASE_WANDER,
					species .. ": a stride from the centre"
				)
				local blocker = library.spawnModel(species):FindFirstChild("Blocker")
				if blocker then
					check(startle.clear >= blocker.Size.X / 2 + 1, species .. ": passes beside a player")
				end
			end
			for _, species in s.rules.SPECIES do
				check(not s.brain.SPECIES[species].startle, "wild animals flee instead")
			end
			check(
				string.find(
					s.read("src/client/EldoriaWildlifeAnim.client.luau"),
					"local MAX_RATE = 2 ",
					1,
					true
				),
				"MAX_RATE"
			)
		end,
	},
	{
		name = "wildlife startle: only a sprint counts, for every race",
		run = function(s)
			local rules, movement = s.rules, s.movement
			local races = 0
			for id, race in s.races.Races do
				races += 1
				local base = movement.baseSpeed(race.WalkSpeedMult)
				local enter = movement.SPRINT_ENTER
				check(enter == 1.2, "threshold")
				check(not rules.sprinting(0, 0, base, enter), id .. ": standing")
				check(not rules.sprinting(base, 0, base, enter), id .. ": jogging")
				check(not rules.sprinting(0, -1.19 * base, base, enter), id .. ": just below")
				check(rules.sprinting(0, -1.21 * base, base, enter), id .. ": just above")
				check(rules.sprinting(1.5 * base * 0.6, 1.5 * base * 0.8, base, enter), id .. ": sprint")
			end
			check(races == 4, "all races")
			local server = s.read("src/server/Wildlife.server.luau")
			check(string.find(server, "fast = Rules.sprinting(", 1, true), "measured on the server")
			check(
				string.find(server, "brain:step(position, threat, players)", 1, true),
				"handed to the brain"
			)
		end,
	},
	{
		name = "wildlife startle: a sprinting player starts it from every calm state, others and distance do not",
		run = function(s)
			local here = { x = 0, z = 0 }
			local radius = s.brain.STARTLE_RADIUS
			local function player(x: number, fast: boolean): any
				return { { x = x, z = 0, fast = fast } }
			end
			for _, species in STARTLED do
				for _, roll in { 0.2, 0.4, 0.6 } do -- graze, rest (birds: walk), walk
					local brain, world = newBrain(s, species, nil, 6)
					world.time, world.roll = 6, roll
					local calm = brain:step(here, nil, {})
					check(calm ~= "idle", species .. ": busy")
					world.time += 0.2
					check(brain:step(here, nil, player(5, false)) == calm, species .. ": a jogger is ignored")
					check(brain:step(here, nil, player(radius + 0.1, true)) == calm, species .. ": too far")
					local state, goal, speed = brain:step(here, nil, player(radius - 0.1, true))
					check(
						state == "startle" and speed == s.brain.TAME[species].startle.run,
						species .. ": runs"
					)
					check(goal.x < 0, species .. ": away from the player")
					brain:alarm({ x = 1, z = 0 })
					check(brain.state == "startle", "no alarm for tame animals")
				end
			end
			for _, species in { "Deer", "RoeDeer", "Rabbit", "Wolf" } do
				local brain, world = newBrain(s, species, nil, 6)
				for i = 1, 200 do
					world.time += 0.5
					world.roll = (i * 0.137) % 1
					local state = brain:step(here, nil, player(3, true))
					check(state ~= "startle" and state ~= "flee", species .. ": unchanged")
				end
			end
			local wild = newBrain(s, "Deer")
			check(wild:step(here, nil, player(3, true)) == "idle", "wild animals only know the threat")
		end,
	},
	{
		name = "wildlife startle: 2 s and 2 strides inside the disc from every start, one stride per leg, never through the player",
		run = function(s)
			local radius = s.brain.STARTLE_RADIUS
			for _, species in STARTLED do
				local startle = s.brain.TAME[species].startle
				for _, wander in { 6, 9 } do
					local started, refused = 0, 0
					for ring = 0, 4 do
						for turn = 0, (if ring == 0 then 0 else 7) do
							local a = turn * math.pi / 4 + ring
							local from =
								{ x = math.cos(a) * wander * ring / 4, z = math.sin(a) * wander * ring / 4 }
							for side = 0, 11 do
								for _, d in { 1, 2, 3, 4.5, 6, 9, radius - 0.01 } do
									local b = side * math.pi / 6
									local player =
										{ x = from.x + math.cos(b) * d, z = from.z + math.sin(b) * d }
									local tag =
										`{species} r{wander} from {from.x},{from.z} player {player.x},{player.z}`
									local run = runStartled(s, species, wander, from, player)
									if not run then
										refused += 1
										-- only a player close beside it, between the animal and the disc, may stop it
										check(d < 6 and ring > 0, tag .. ": refused")
										continue
									end
									started += 1
									check(run.seconds >= 2 - 1e-6, `{tag}: {run.seconds} s`)
									check(run.studs >= 2 * startle.stride, `{tag}: {run.studs} studs`)
									check(run.home.x == 0 and run.home.z == 0, "home stays")
									for _, leg in run.legs do
										check(leg.studs >= startle.stride - 1e-6, `{tag}: leg of {leg.studs}`)
										check(
											span(leg.to, run.home) <= wander + 1e-6,
											tag .. ": inside the disc"
										)
										local limit = math.min(startle.clear, span(leg.from, player))
										check(
											segmentDistance(player, leg.from, leg.to) >= limit - 1e-3,
											tag .. ": through the player"
										)
									end
								end
							end
						end
					end
					check(
						refused < 0.15 * started,
						`{species} r{wander}: {refused} refused, {started} started`
					)
				end
			end
		end,
	},
	{
		name = "wildlife startle: cooldown, then calm states and a new run",
		run = function(s)
			local cooldown = s.brain.STARTLE_COOLDOWN
			for _, species in STARTLED do
				local run = runStartled(s, species, 9, { x = 0, z = 0 }, { x = 5, z = 0 })
				local brain, world = run.brain, run.world
				local ended = world.time
				local seen: { [string]: boolean } = {}
				local random = sequence()
				while world.time < ended + cooldown - 0.3 do
					world.time += THINK
					world.roll = random()
					local state = brain:step(run.at, nil, { { x = run.at.x + 4, z = run.at.z, fast = true } })
					check(state ~= "startle", species .. ": cooldown")
					seen[state] = true
				end
				check(
					seen.idle and (seen.graze or seen.walk or seen.rest),
					species .. ": calm states in between"
				)
				world.time = ended + cooldown + 0.1
				local again = brain:step({ x = 0, z = 0 }, nil, { { x = 4, z = 0, fast = true } })
				check(again == "startle", species .. ": startles again")
			end
		end,
	},
	{
		name = "wildlife startle: nowhere to go does not start it, a later dead end or a stuck animal ends it",
		run = function(s)
			local here = { x = 0, z = 0 }
			local fast = { { x = 5, z = 0, fast = true } }
			local open, asked = false, 0
			local brain, world = newBrain(s, "Horse", function()
				asked += 1
				return open
			end, 6)
			check(brain:step(here, nil, fast) == "idle", "no way: stays calm")
			local before = asked
			check(before > 0, "asked")
			world.time = 0.5
			check(brain:step(here, nil, fast) == "idle" and asked == before, "no new search at once")
			open, world.time = true, 1.1
			local state, goal = brain:step(here, nil, fast)
			check(state == "startle", "tries again")
			open, world.time = false, 1.7
			check(brain:step(goal, nil, fast) == "idle", "a dead end ends the run")
			world.time = 4
			check(brain:step(goal, nil, fast) ~= "startle", "with the cooldown")

			local held, hworld = newBrain(s, "Cow", nil, 6)
			check(held:step(here, nil, fast) == "startle", "starts")
			local seconds = 0
			while held.state == "startle" do
				hworld.time += THINK
				seconds += THINK
				held:step(here, nil, fast)
				check(seconds < 3, "a stuck animal stops running")
			end
			local slow, sworld = newBrain(s, "Cow", nil, 6)
			slow:step(here, nil, fast)
			local at = 0
			while slow.state == "startle" do
				sworld.time += THINK
				at += 0.15 -- moves, but never arrives
				slow:step({ x = -at % 3, z = 0 }, nil, fast)
				check(sworld.time < 7, "the run has a longest duration")
			end
		end,
	},
	{
		name = "wildlife showcase: twelve species on a ring, apart from each other and on a clear floor",
		run = function(s)
			local tame, floors = s.tame, floorOf(s, { { -200, 200, -5, 10, -200, 200 } })
			check(#tame.SHOWCASE == 12, "one of each")
			local names = table.clone(tame.SHOWCASE)
			local library = table.clone(s.loadLibrary().SPECIES)
			table.sort(names)
			table.sort(library)
			check(table.concat(names, ",") == table.concat(library, ","), "exactly the library species")
			local function ring(floor: any): { any }
				local spots = {}
				for index in tame.SHOWCASE do
					local spot = tame.showcaseSpot(index, { x = 0, y = 10, z = 0 }, spots, floor)
					if spot then
						local d = math.sqrt(spot.x ^ 2 + spot.z ^ 2)
						check(
							d >= 30 and d <= 70 and math.abs(spot.y - 10) < 1e-3,
							"on the ring, on the floor"
						)
						check(tame.free(spot, spots, tame.SHOWCASE_GAP), "apart")
						table.insert(spots, spot)
					end
				end
				return spots
			end
			check(#ring(floors) == 12, "all placed on a plain floor")
			-- a solid house on slot 1 and a low roof over slot 4: both still find a free place
			local built = floorOf(s, {
				{ -200, 200, -5, 10, -200, 200 },
				{ 46, 54, 10, 30, -5, 5 },
				{ -5, 5, 13, 14, 45, 55 },
			})
			local spots = ring(built)
			check(#spots == 12, "moved aside")
			for _, spot in spots do
				check(not (spot.x > 46 and spot.x < 54 and math.abs(spot.z) < 5), "not in the house")
				check(not (math.abs(spot.x) < 5 and spot.z > 45 and spot.z < 55), "not under the low roof")
			end
			check(#ring(floorOf(s, {})) == 0, "no floor, no animal")
			check(tame.SHOWCASE_GAP - 2 * tame.SHOWCASE_WANDER >= 8, "wandering animals do not meet")
		end,
	},
	{
		name = "wildlife floor: roofs, solids, water, steps and walls",
		run = function(s)
			local ground = { -100, 100, -5, 0, -100, 100 }
			local water = s.roblox.Enum.Material.Water
			local floor = floorOf(s, {
				ground,
				{ 10, 20, 12, 13, -5, 5 }, -- roof
				{ 30, 40, 0, 8, -5, 5 }, -- solid block
				{ 50, 60, 0, 1, -5, 5, water },
				{ -21, -20, 0, 10, -50, 50 }, -- wall
				{ -60, -50, 0, 3, -5, 5 }, -- platform
			})
			check(floor.floorAt(0, 0, 0, 6) == 0, "open floor")
			check(floor.floorAt(15, 0, 0, 6) == 0, "the room, not the roof")
			check(floor.floorAt(15, 0, 0, 13) == 13, "too low for a tall animal: only the roof is left")
			check(floor.floorAt(35, 0, 0, 6) == 8, "never inside a solid")
			check(floor.floorAt(55, 0, 0, 6) == nil, "no water")
			check(floor.floorAt(500, 0, 0, 6) == nil, "no floor")
			check(floor.clear(0, 0, 0, 4.5) and not floor.clear(-17, 0, 0, 4.5), "beside a wall")
			local walk = s.tame.floorWalkable
			local from = { x = 0, y = 0, z = 0 }
			check(walk(floor, from, { x = 5, z = 0 }, 6), "free way")
			check(not walk(floor, { x = -10, y = 0, z = 0 }, { x = -30, z = 0 }, 6), "through a wall")
			check(not walk(floor, { x = -40, y = 0, z = 0 }, { x = -55, z = 0 }, 6), "up a high step")
			check(not walk(floor, { x = 45, y = 0, z = 0 }, { x = 55, z = 0 }, 6), "into the water")
		end,
	},
	{
		name = "wildlife farms: fixed groups near the villages of the map data, capped, only near players",
		run = function(s)
			local tame, rules = s.tame, s.rules
			local groups = tame.farmGroups(s.navData.realms.four)
			local villages: { [string]: any } = {}
			for _, poi in s.navData.realms.four.pois do
				villages[poi.id] = poi
			end
			local kinds: { [string]: boolean } = {}
			for _, group in groups do
				local poi = villages[group.village]
				check(poi and poi.x == group.x and poi.z == group.z, "the centre comes from the data")
				check(string.sub(group.village, 1, 8) == "village_", "no castles, no burnt villages")
				for _, species in group.members do
					kinds[species] = true
					check(
						s.brain.TAME[species] and not table.find(rules.SPECIES, species),
						"farm animals only"
					)
				end
			end
			for _, species in { "Pig", "Sheep", "Goat", "Cow", "Horse", "Hen", "Rooster", "Goose" } do
				check(kinds[species], species)
			end
			check(not kinds.Wolf, "the wolf stays an enemy")
			check(#tame.farmGroups(nil) == 0 and #tame.farmGroups({ pois = {} }) == 0, "no map data")

			local random = sequence()
			for _, group in groups do
				group.spots = tame.groupSpots(group, groups, rules.standable, flat(), random)
				check(group.spots and #group.spots == #group.members, "a spot for every member")
				for i, spot in group.spots do
					check(math.sqrt((spot.x - group.x) ^ 2 + (spot.z - group.z) ^ 2) <= group.radius, "near")
					for k = 1, i - 1 do
						check(tame.free(spot, { group.spots[k] }, 3), "members apart")
					end
				end
			end
			check(
				tame.groupSpots(groups[1], groups, rules.standable, flat("Cobblestone"), random) == nil,
				"no natural ground: skipped"
			)

			local function active(players: { any }): (number, number)
				tame.updateActive(groups, players)
				local count, total = 0, 0
				for _, group in groups do
					if group.active then
						count += 1
						total += #group.members
					end
				end
				return count, total
			end
			check(active({}) == 0, "nobody there")
			local spot = groups[1].spots[1]
			check(
				tame.wanted(groups[1], { spot }) and not tame.wanted(groups[1], {}),
				"searched near players"
			)
			active({ { x = spot.x + 299, z = spot.z } })
			check(groups[1].active, "in reach")
			active({ { x = spot.x + 330, z = spot.z } })
			check(groups[1].active, "kept at the edge")
			active({ { x = spot.x + 341, z = spot.z } })
			check(not groups[1].active, "removed when far")
			active({ { x = spot.x + 330, z = spot.z } })
			check(not groups[1].active, "not spawned at the edge")
			local everywhere = {}
			for _, group in groups do
				table.insert(everywhere, { x = group.x, z = group.z })
			end
			local _, total = active(everywhere)
			check(total > 0 and total <= tame.FARM_TOTAL and tame.FARM_TOTAL == 24, "cap")

			local house = flat()
			house.open = function(x: number, _z: number)
				return x < 4 or x > 6
			end
			local walk = tame.groundWalkable
			check(walk(rules.standable, flat(), { x = 0, z = 0 }, { x = 10, z = 0 }), "free way")
			check(
				not walk(rules.standable, house, { x = 0, z = 0 }, { x = 10, z = 0 }),
				"not through a house"
			)
		end,
	},
	{
		name = "wildlife rules: ring, herd size, caps, roles",
		run = function(s)
			local rules = s.rules
			local hub, sandbox, realm = rules.modes("hub"), rules.modes("sandbox"), rules.modes("realm")
			check(hub.showcase and not hub.ambient and not hub.farm, "hub: the showcase only")
			check(sandbox.showcase and sandbox.ambient and not sandbox.farm, "sandbox: showcase and ambient")
			check(realm.ambient and realm.farm and not realm.showcase, "realm: ambient and farms")
			check(rules.modes(nil) == nil and rules.modes("other") == nil, "nothing elsewhere")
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
		name = "wildlife library: assembles the quad and bird rigs at manifest size and pose, fur kept",
		run = function(s)
			local ids = {}
			for i, species in s.loadLibrary().SPECIES do
				ids[species] = 10 + i
			end
			local library, figures, creatures, warnings = startLibrary(s, ids)
			check(#library.SPECIES == 12, "twelve animals")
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
					model:GetAttribute("RigKind") == entry.rigKind
						and model:GetAttribute("RigStyle") == "Parts",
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
					check(mesh:FindFirstChildOfClass("SurfaceAppearance"), `{species} {part.name}: fur lost`)
					check(not mesh:FindFirstChildOfClass("Attachment"), "other imported children removed")
					local motor = model:FindFirstChild(part.motor, true)
					check(motor and motor:IsA("Motor6D"), `{species}: motor {part.motor} found by name`)
					check((motor.Part0.CFrame * motor.C0).Position:FuzzyEq(part.pivot, 1e-3), "pivot")
					check((motor.Part1.CFrame * motor.C1).Position:FuzzyEq(part.pivot, 1e-3), "pivot child")
					check(
						entry.rigKind == "Bird" or motor.Name == s.pose.QuadJoints[i],
						"joint names of CreaturePose"
					)
				end
				local root = model:FindFirstChild("HumanoidRootPart")
				check(root.CanCollide == false and root.CanQuery == wolf, "root")
				local spawned = library.spawnModel(species)
				check(spawned ~= model, "a clone")
				local fur = 0
				local large = not table.find({ "Rabbit", "Wolf", "Hen", "Rooster", "Goose" }, species)
				local blocker = spawned:FindFirstChild("Blocker")
				check((blocker ~= nil) == large, `{species}: blocker`)
				check(model:FindFirstChild("Blocker") == nil, "never on the template")
				if blocker then
					check(blocker.CanCollide and not blocker.CanTouch and not blocker.CanQuery, "solid only")
					check(blocker.Massless and not blocker.Anchored and blocker.Transparency == 1, "unseen")
					check(blocker.CollisionGroup == "AmbientBlocker", "group")
					local weld = blocker:FindFirstChildOfClass("WeldConstraint")
					check(weld.Part0 == spawned.PrimaryPart and weld.Part1 == blocker, "welded to the root")
					local y = blocker.CFrame.Position.Y
					check(math.abs(y - blocker.Size.Y / 2) < 1e-3, "stands on the ground")
					check(y + blocker.Size.Y / 2 >= 3.5 - 1e-3, `{species}: reaches the torso`)
				end
				for _, item in spawned:GetDescendants() do
					if item:IsA("BasePart") and item ~= blocker then
						check(not item.CanCollide and not item.CanQuery and not item.CanTouch, "peaceful")
					elseif item:IsA("SurfaceAppearance") then
						fur += 1
					end
				end
				check(fur == #entry.parts, "fur in the clone")
			end
		end,
	},
	{
		name = "wildlife collision: groups registered once, blockers collide with players only",
		run = function(s)
			local registered, matrix, registrations = { "Default" }, {}, 0
			local physics = {}
			function physics.IsCollisionGroupRegistered(_self: any, name: string): boolean
				return table.find(registered, name) ~= nil
			end
			function physics.RegisterCollisionGroup(_self: any, name: string)
				registrations += 1
				table.insert(registered, name)
			end
			function physics.GetRegisteredCollisionGroups(_self: any): { any }
				local out = {}
				for _, name in registered do
					table.insert(out, { name = name })
				end
				return out
			end
			function physics.CollisionGroupSetCollidable(_self: any, a: string, b: string, on: boolean)
				check(a == "AmbientBlocker", "only the blocker row changes")
				matrix[b] = on
			end
			startLibrary(s, {}, nil, { physics = physics })
			startLibrary(s, {}, nil, { physics = physics })
			check(registrations == 2, "registered once")
			check(matrix.Players == true, "players")
			check(matrix.Default == false and matrix.AmbientBlocker == false, "nothing else")
		end,
	},
	{
		name = "wildlife collision: player parts join the player group, also later ones; connections end",
		run = function(s)
			local open = 0
			local function signal(): any
				local handlers = {}
				return {
					Connect = function(_self: any, fn: any): any
						table.insert(handlers, fn)
						open += 1
						return {
							Disconnect = function()
								table.remove(handlers, table.find(handlers, fn))
								open -= 1
							end,
						}
					end,
					fire = function(...)
						for _, fn in table.clone(handlers) do
							fn(...)
						end
					end,
				}
			end
			local function part(base: boolean): any
				return {
					CollisionGroup = "Default",
					IsA = function(_self: any, _class: string): boolean
						return base
					end,
				}
			end
			local function character(items: { any }): any
				return {
					DescendantAdded = signal(),
					GetDescendants = function(): { any }
						return items
					end,
				}
			end
			local first, other = part(true), part(false)
			local body = character({ first, other })
			local player = { Character = body, CharacterAdded = signal(), CharacterRemoving = signal() }
			local players = {
				PlayerAdded = signal(),
				PlayerRemoving = signal(),
				GetPlayers = function(): { any }
					return { player }
				end,
			}
			startLibrary(s, {}, nil, { players = players })
			check(first.CollisionGroup == "Players", "present part")
			check(other.CollisionGroup == "Default", "not a part")
			local late = part(true)
			body.DescendantAdded.fire(late)
			check(late.CollisionGroup == "Players", "added part")
			local nextPart = part(true)
			player.CharacterAdded.fire(character({ nextPart }))
			check(nextPart.CollisionGroup == "Players", "respawn")
			local stale = part(true)
			body.DescendantAdded.fire(stale)
			check(stale.CollisionGroup == "Default", "old character let go")
			players.PlayerRemoving.fire(player)
			check(open == 2, "only PlayerAdded and PlayerRemoving stay")
		end,
	},
	{
		name = "wildlife library: no id is silent, a broken asset skips the species, warns once and settles the wolf",
		run = function(s)
			local library, figures, creatures, warnings = startLibrary(s, {})
			check(#warnings == 0 and #creatures:GetChildren() == 0, "not uploaded: silent")
			check(figures.settled("Wolf") and not library.isBuilt("Deer"), "settled, nothing built")
			check(library.spawnModel("Deer") == nil, "no model")
			for _, mode in { "missing", "stale" } do
				local broken, f, folder, said = startLibrary(s, { Wolf = 14 }, mode)
				check(not broken.isBuilt("Wolf") and f.settled("Wolf"), mode)
				check(folder:FindFirstChild("Wolf_Default") == nil, mode .. ": nothing published")
				check(#said == 1, mode .. ": one warning")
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
		name = "wildlife: wiring (own folder, server-owned, role modes, started before the first spawn round)",
		run = function(s)
			local server = s.read("src/server/Wildlife.server.luau")
			check(string.find(server, 'folder.Name = "Wildlife"', 1, true), "own folder")
			check(not string.find(server, "workspace.Enemies =", 1, true), "never the enemy folder")
			check(string.find(server, "Rules.modes(placeBoot.role)", 1, true), "role gate")
			check(string.find(server, "root.SetNetworkOwner, root, nil", 1, true), "server owned")
			local main = s.read("src/server/EldoriaServer.server.luau")
			local started = string.find(main, "require(script.Parent.WildlifeLibrary).start()", 1, true)
			local loop = string.find(main, "FigureLibrary.settled(def[1].Template)", 1, true)
			check(started and loop and started < loop, "wolf registered first")
		end,
	},
}

return cases
