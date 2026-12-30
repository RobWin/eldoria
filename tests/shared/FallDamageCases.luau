--!strict
-- Tests for fall damage: FallDamageRules (pure), and FallDamage + EldoriaFallDamage.server on a fake world.
type Case = { name: string, run: (any) -> () }

local GRAVITY = 196.2
local STEP = 0.05
local JUMP = 50 -- vendor JumpPower; elf 57.5
local UNIVERSE, HUB, FOUR = 10791440766, 139294693100935, 76842038277632

local function expect(condition: any, message: string?)
	assert(condition, message or "expectation failed")
end

local function near(a: any, b: number, tolerance: number?): boolean
	return type(a) == "number" and math.abs(a - b) <= (tolerance or 0.005)
end

-- A body over a floor function; samples the tracker like the server does.
local function simulate(rules: any, floorOf: (number) -> number?): any
	local sim: any = { t = 0, y = floorOf(0) or 0, v = 0, falls = {} :: { number }, tracker = rules.new() }
	function sim.sample(extra: any?)
		local ground = floorOf(sim.t)
		local sample: any = { now = sim.t, feet = sim.y, velocity = sim.v }
		if ground ~= nil and sim.y - ground <= 10 then
			sample.ground = ground
		end
		for key, value in pairs(extra or {}) do
			sample[key] = value
		end
		if sample.still == nil then
			sample.still = sim.t - (sim.changedAt or sim.t)
		end
		if sample.feet ~= sim.lastFeet then
			sim.lastFeet, sim.changedAt = sample.feet, sim.t
		end
		local fallen = rules.step(sim.tracker, sample)
		if fallen then
			table.insert(sim.falls, fallen)
		end
	end
	function sim.stand(seconds: number)
		for _ = 1, math.ceil(seconds / STEP) do
			sim.t += STEP
			sim.y, sim.v = floorOf(sim.t) or sim.y, 0
			sim.sample()
		end
	end
	-- Free flight with an upward start speed until the floor; `phase` shifts the sample times.
	function sim.fly(speed: number, phase: number?, extra: any?)
		local fine, untilSample = STEP / 50, phase or STEP
		sim.v = speed
		while true do
			sim.t += fine
			sim.v -= GRAVITY * fine
			sim.y += sim.v * fine
			untilSample -= fine
			local ground = floorOf(sim.t)
			local down = ground ~= nil and sim.v < 0 and sim.y <= ground
			if down then
				sim.y, sim.v = ground :: number, 0
			end
			if untilSample <= 1e-9 then
				untilSample += STEP
				sim.sample(extra)
			end
			if down then
				return
			end
		end
	end
	function sim.worst(): number
		local worst = 0
		for _, height in ipairs(sim.falls) do
			worst = math.max(worst, height)
		end
		return worst
	end
	return sim
end

-- Runs down stairs at 30 studs/s of height (elf sprint, 45 degrees) from 200 studs, seen at the given times.
-- Each entry is { seconds since the last sample, seconds of the way the server sees, feet above the step }.
local function stairs(rules: any, samples: { { number } }): any
	local sim: any = simulate(rules, function()
		return 200
	end)
	sim.stand(1.5)
	local way = 0
	local function run(count: number)
		for _ = 1, count do
			sim.t += STEP
			way += STEP
			sim.sample({ feet = 200 - 30 * way, velocity = -30, ground = 200 - 30 * way })
		end
	end
	run(10)
	for _, entry in ipairs(samples) do
		sim.t += entry[1]
		way += entry[2]
		local step, hop = 200 - 30 * way, entry[3] or 0
		sim.sample({ feet = step + hop, velocity = if hop > 0 then -10 else -30, ground = step })
	end
	run(10)
	return sim
end

-- Stands on a floor of `height` for 1.5 s; the floor is gone (0) after drop().
local function tower(rules: any, height: number): any
	local floor = height
	local sim: any = simulate(rules, function()
		return floor
	end)
	sim.stand(1.5)
	sim.drop = function(to: number?)
		floor = to or 0
	end
	return sim
end

-- The registry and the server script on a fake world: a flat floor or water at world.floor.
local function fakeServer(s: any, placeId: number): any
	local vector = {}
	local function vec(x: number, y: number, z: number): any
		return setmetatable({ X = x, Y = y, Z = z }, vector)
	end
	vector.__add = function(a: any, b: any): any
		return vec(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
	end
	local function signal(): any
		local self = { handlers = {} :: { [any]: any } }
		function self.Connect(_: any, handler: any): any
			local connection = {}
			self.handlers[connection] = handler
			function connection.Disconnect(_self: any)
				self.handlers[connection] = nil
			end
			return connection
		end
		function self.fire(...: any)
			for _, handler in pairs(table.clone(self.handlers)) do
				handler(...)
			end
		end
		function self.count(): number
			local n = 0
			for _ in pairs(self.handlers) do
				n += 1
			end
			return n
		end
		return self
	end
	local world: any = { floor = 0, water = nil, truss = false, clock = 0, warnings = {} :: { string } }
	local players: any = {
		PlayerAdded = signal(),
		PlayerRemoving = signal(),
		GetPlayers = function(): { any }
			return {}
		end,
	}
	local heartbeat = signal()
	local grass, water = {}, {}
	local function surface(origin: any, direction: any): any
		local top, material = world.floor, grass
		if world.water ~= nil and world.water > top and origin.Y > world.water then
			top, material = world.water, water
		end
		if origin.Y < top or origin.Y + direction.Y > top then
			return nil
		end
		return { Position = vec(origin.X, top, origin.Z), Normal = vec(0, 1, 0), Material = material }
	end
	local eldoria: any = { PlaceConfig = s.placeConfig, FallDamageRules = s.rules, RaceData = s.races }
	function eldoria.WaitForChild(_: any, name: string): any
		return eldoria[name]
	end
	local services: any = {
		Players = players,
		RunService = { Heartbeat = heartbeat },
		ReplicatedStorage = {
			WaitForChild = function(): any
				return eldoria
			end,
		},
	}
	local siblings: any = {}
	local environment: any = {
		game = {
			PlaceId = placeId,
			GameId = UNIVERSE,
			GetService = function(_: any, name: string): any
				return services[name]
			end,
		},
		script = { Parent = siblings },
		require = function(target: any): any
			return target
		end,
		warn = function(message: string)
			table.insert(world.warnings, message)
		end,
		os = {
			clock = function(): number
				return world.clock
			end,
		},
		Enum = { RaycastFilterType = { Exclude = 1 }, Material = { Water = water } },
		RaycastParams = {
			new = function(): any
				return {}
			end,
		},
		OverlapParams = {
			new = function(): any
				return {}
			end,
		},
		Vector3 = { new = vec },
		CFrame = {
			new = function(position: any): any
				return position
			end,
		},
		Region3 = {
			new = function(low: any): any
				return low
			end,
		},
		workspace = {
			Raycast = function(_: any, origin: any, direction: any): any
				return surface(origin, direction)
			end,
			Blockcast = function(_: any, origin: any, _size: any, direction: any): any
				local trim = world.trim -- an edge beside the centre ray
				if trim and origin.Y >= trim and origin.Y + direction.Y <= trim then
					return { Position = vec(1, trim, 0), Normal = vec(0, 1, 0), Material = grass }
				end
				return surface(origin, direction)
			end,
			GetPartBoundsInBox = function(): { any }
				return if world.truss
					then {
						{
							IsA = function(_: any, class: string): boolean
								return class == "TrussPart"
							end,
						},
					}
					else {}
			end,
			Terrain = {
				ReadVoxelChannels = function(_: any, low: any): any
					local filled = if world.water then math.clamp((world.water - low.Y) / 4, 0, 1) else 0
					return { LiquidOccupancy = { { { filled } } } }
				end,
			},
		},
	}
	siblings.WaterProbe = s.load("src/server/WaterProbe.luau", environment)
	siblings.FallDamage = s.load("src/server/FallDamage.luau", environment)
	s.load("src/server/EldoriaFallDamage.server.luau", environment)

	function world.join(raceId: any): any
		local humanoid: any = { MaxHealth = 200, Health = 200, HipHeight = 2, hits = 0 }
		function humanoid.TakeDamage(self: any, amount: number)
			self.Health -= amount
			self.hits += 1
		end
		local root = {
			Position = vec(0, world.floor + 3, 0),
			Size = vec(2, 2, 1),
			AssemblyLinearVelocity = vec(0, 0, 0),
			Anchored = false,
		}
		local character = {
			GetAttribute = function(_: any, name: string): any
				return if name == "RaceId" then raceId else nil
			end,
			FindFirstChildOfClass = function(): any
				return humanoid
			end,
			FindFirstChild = function(): any
				return root
			end,
		}
		local player: any =
			{ Parent = players, CharacterAdded = signal(), CharacterRemoving = signal(), Character = nil }
		players.PlayerAdded.fire(player)
		player.CharacterAdded.fire(character)
		return { player = player, character = character, humanoid = humanoid, root = root }
	end
	function world.tick()
		world.clock += STEP
		heartbeat.fire(STEP)
	end
	function world.stand(body: any, seconds: number)
		body.root.Position = vec(0, world.floor + 3, 0)
		body.root.AssemblyLinearVelocity = vec(0, 0, 0)
		for _ = 1, math.ceil(seconds / STEP) do
			world.tick()
		end
	end
	function world.fall(body: any, floor: number, edge: number?)
		world.floor = floor
		local y, v = body.root.Position.Y, 0
		local stop = math.max(floor, world.water or floor, edge or floor) + 3
		while y > stop do
			v -= GRAVITY * STEP
			y = math.max(y + v * STEP, stop)
			body.root.Position = vec(0, y, 0)
			body.root.AssemblyLinearVelocity = vec(0, v, 0)
			world.tick()
		end
		body.root.AssemblyLinearVelocity = vec(0, 0, 0)
		world.tick()
	end
	world.players, world.heartbeat, world.registry = players, heartbeat, siblings.FallDamage
	return world
end

local cases: { Case } = {
	{
		name = "fall damage: nothing up to 10 studs, linear between, death from 48",
		run = function(s)
			local f = s.rules.fraction
			expect(f(-5) == 0 and f(0) == 0 and f(10) == 0 and f(0 / 0) == 0)
			expect(near(f(16), 0.158) and near(f(24), 0.368) and near(f(35), 0.658))
			expect(f(47.9) < 1 and f(48) == 1 and f(500) == 1)
		end,
	},
	{
		name = "fall damage: each race has its own factor on the height, no race counts as 1",
		run = function(s)
			local f = s.rules.fraction
			local expected = {
				Elf = { factor = 0.75, safe = 13.3, dead = 64 },
				Human = { factor = 1, safe = 10, dead = 48 },
				Dwarf = { factor = 0.9, safe = 11.1, dead = 53.4 },
				Orc = { factor = 1.1, safe = 9, dead = 43.7 },
			}
			for raceId, race in pairs(s.races.Races) do
				local want = expected[raceId]
				expect(want ~= nil and race.FallMult == want.factor, raceId)
				expect(f(want.safe, race.FallMult) == 0 and f(want.safe + 0.2, race.FallMult) > 0, raceId)
				expect(f(want.dead, race.FallMult) == 1 and f(want.dead - 0.2, race.FallMult) < 1, raceId)
				-- Even measured from its top, a jump of this race stays below its safe height.
				expect(f((JUMP * race.JumpMult) ^ 2 / (2 * GRAVITY), race.FallMult) == 0, raceId)
			end
			for _, bad in ipairs({ 0, -1, 0 / 0, math.huge, "2", false } :: { any }) do
				expect(f(29, bad) == 0.5, tostring(bad))
			end
			expect(f(29) == 0.5)
		end,
	},
	{
		name = "fall damage: a jump on flat ground never hurts, whatever the sample times",
		run = function(s)
			for _, power in ipairs({ JUMP, JUMP * 1.15, JUMP * 1.2 }) do
				for phase = 1, 10 do
					local sim = tower(s.rules, 30)
					for _ = 1, 4 do
						sim.fly(power, phase * STEP / 10)
					end
					sim.stand(0.2)
					expect(sim.worst() < 0.01, `jump {power} phase {phase}: {sim.worst()}`)
				end
			end
		end,
	},
	{
		name = "fall damage: a fall is measured from the ground left, with and without a jump",
		run = function(s)
			for _, height in ipairs({ 12, 16, 24, 48, 120 }) do -- below 10 a drop after standing still counts as walked
				for _, speed in ipairs({ 0, JUMP, JUMP * 1.15 }) do
					for phase = 1, 10 do
						local sim = tower(s.rules, height)
						sim.drop()
						sim.fly(speed, phase * STEP / 10)
						sim.stand(0.2)
						expect(#sim.falls == 1, `one landing from {height}`)
						expect(near(sim.falls[1], height, 0.01), `{height}: {sim.falls[1]}`)
					end
				end
			end
		end,
	},
	{
		name = "fall damage: jumping again at the moment of landing does not avoid it",
		run = function(s)
			for phase = 1, 10 do
				local sim = tower(s.rules, 60)
				sim.drop()
				sim.fly(0, phase * STEP / 10)
				sim.fly(JUMP, phase * STEP / 10)
				sim.stand(0.5)
				expect(s.rules.fraction(sim.worst()) == 1, `phase {phase}: {sim.worst()}`)
			end
		end,
	},
	{
		name = "fall damage: frozen positions of a lagging client are no slow descent",
		run = function(s)
			local sim = tower(s.rules, 60)
			sim.drop()
			sim.y, sim.v = 30, -100
			for _ = 1, 20 do
				sim.t += STEP
				sim.sample()
			end
			expect(#sim.falls == 0)
			sim.stand(0.1)
			expect(near(sim.falls[1], 60))
		end,
	},
	{
		name = "fall damage: a slow way down (ladder, platform) never hurts, a fall from it counts from there",
		run = function(s)
			local sim = tower(s.rules, 60)
			sim.drop()
			while sim.y > 30 do
				sim.t += STEP
				sim.y, sim.v = sim.y - 12 * STEP, -12
				sim.sample()
			end
			expect(#sim.falls == 0)
			sim.fly(0)
			sim.stand(0.2)
			expect(sim.worst() > 29 and sim.worst() < 35, tostring(sim.worst()))
		end,
	},
	{
		name = "fall damage: a stop on something the probe misses is a landing, holding a truss is not",
		run = function(s)
			for _, truss in ipairs({ false, true }) do
				local sim = tower(s.rules, 60)
				sim.drop()
				sim.y, sim.v = 45, -70
				sim.t += STEP
				sim.sample()
				for _ = 1, 12 do
					sim.y, sim.v = 30, 0
					sim.t += STEP
					sim.sample({ climbable = truss })
				end
				if truss then
					expect(#sim.falls == 0, "caught")
				else
					expect(#sim.falls == 1 and near(sim.falls[1], 30), "landed")
				end
			end
		end,
	},
	{
		name = "fall damage: passing a truss in free fall, or jumping beside it, resets nothing",
		run = function(s)
			local sim = tower(s.rules, 50)
			sim.drop()
			sim.fly(JUMP, nil, { climbable = true })
			sim.stand(0.2)
			expect(near(sim.worst(), 50, 0.01), tostring(sim.worst()))
		end,
	},
	{
		name = "fall damage: water, a seat and an anchored root end a fall",
		run = function(s)
			for _, key in ipairs({ "water", "held" }) do
				local sim = tower(s.rules, 80)
				sim.drop()
				sim.y, sim.v = 5, -120
				sim.t += STEP
				sim.sample({ [key] = true })
				sim.stand(2)
				expect(sim.worst() <= 5, key) -- only the rest of the way
			end
		end,
	},
	{
		name = "fall damage: a fast slide on a steep face is judged where it ends, a walk down never",
		run = function(s)
			local sim = tower(s.rules, 60)
			for _, y in ipairs({ 56, 52, 48, 44, 40 }) do -- 80 studs/s along the face
				sim.t += STEP
				sim.sample({ feet = y, velocity = -80, ground = y - 0.5, steep = true })
			end
			expect(sim.worst() < 1)
			sim.t += 0.2
			sim.sample({ feet = 36, velocity = -20, ground = 36, steep = true })
			expect(sim.worst() > 20, tostring(sim.worst()))

			local walk = tower(s.rules, 60)
			for y = 58, 0, -2 do
				walk.t += STEP
				walk.sample({ feet = y, velocity = -40, ground = y, steep = true })
			end
			expect(walk.worst() <= 2, tostring(walk.worst()))
		end,
	},
	{
		name = "fall damage: a server move has a grace time, also with stale client positions",
		run = function(s)
			local sim = tower(s.rules, 80)
			s.rules.moved(sim.tracker)
			for _, y in ipairs({ 4, 80, 80, 3, 0 }) do
				sim.t += STEP
				sim.sample({ feet = y, velocity = 0, ground = if y == 80 then 80 else 0 })
			end
			sim.drop()
			sim.stand(2)
			expect(#sim.falls == 0)
			-- After the grace time the rule is back.
			local later = tower(s.rules, 30)
			s.rules.moved(later.tracker)
			later.stand(1.2)
			later.drop()
			later.fly(0)
			later.stand(0.1)
			expect(near(later.worst(), 30, 0.01))
		end,
	},
	{
		name = "fall damage: running down stairs costs nothing after a hitch or frozen positions",
		run = function(s)
			local frozen = {}
			for _ = 1, 20 do
				table.insert(frozen, { STEP, 0 })
			end
			local function after(more: { { number } }): { { number } }
				local all = table.clone(frozen)
				table.move(more, 1, #more, #all + 1, all)
				return all
			end
			for name, samples in
				pairs({
					["1 s server hitch"] = { { 1, 1 } },
					["1 s server hitch, first sample stale"] = { { 1, 0 }, { STEP, 1.05 } },
					["frozen, catch-up in one sample"] = after({ { STEP, 1.05 } }),
					["frozen, catch-up in three"] = after({ { STEP, 0.35 }, { STEP, 0.35 }, { STEP, 0.35 } }),
					["hop, hitch, ground"] = { { STEP, STEP, 2 }, { STEP, STEP, 4 }, { 1, 1 } },
					["hitch, hop, ground"] = { { 1, 1, 4 }, { STEP, STEP, 3 }, { STEP, STEP } },
					["hop, hitch, still in a hop, ground"] = {
						{ STEP, STEP, 3 },
						{ 1, 1, 5 },
						{ STEP, STEP, 3 },
						{ STEP, STEP },
					},
					["hop, hitch, catch-up in three hops"] = {
						{ STEP, STEP, 3 },
						{ 1, 0, 3 },
						{ STEP, 0.35, 5 },
						{ STEP, 0.35, 5 },
						{ STEP, 0.35, 3 },
						{ STEP, STEP },
					},
				} :: { [string]: { { number } } })
			do
				local worst = stairs(s.rules, samples).worst()
				expect(s.rules.fraction(worst, 1.1) == 0, `{name}: {worst}`)
			end
		end,
	},
	{
		name = "fall damage: a hitch before, at or during a fall from 48 studs does not save anybody",
		run = function(s)
			for _, hitch in ipairs({ 0.3, 0.7, 1.5 }) do
				-- Seconds from the ledge to the last sample before the hitch; the fall takes 0.7 s.
				for _, start in ipairs({ -0.3, -0.1, -0.02, 0.02, 0.1, 0.35, 0.6 }) do
					local sim = tower(s.rules, 48)
					sim.drop()
					local fallen = start
					local function look()
						local t = math.max(fallen, 0)
						sim.y = math.max(48 - GRAVITY / 2 * t * t, 0)
						sim.v = if sim.y > 0 then -GRAVITY * t else 0
						local ground = if fallen <= 0 then 48 elseif sim.y <= 10 then 0 else nil
						sim.sample({ ground = ground })
					end
					look()
					sim.t += hitch
					fallen += hitch
					look()
					for _ = 1, 30 do
						sim.t += STEP
						fallen += STEP
						look()
					end
					expect(#sim.falls == 1 and near(sim.falls[1], 48), `{hitch} at {start}: {sim.worst()}`)
				end
			end
		end,
	},
	{
		name = "fall damage: a drop without a sample in the air is billed, after a server move it is free",
		run = function(s)
			for _, still in ipairs({ STEP, 0.7, 5 }) do
				for _, moved in ipairs({ false, true }) do
					local sim = tower(s.rules, 60)
					if moved then
						s.rules.moved(sim.tracker)
					end
					sim.t += STEP
					sim.sample({ feet = 0, ground = 0, still = still })
					sim.drop()
					sim.stand(1.5)
					expect(sim.worst() == (if moved then 0 else 60), `{still} {moved}: {sim.worst()}`)
				end
			end
		end,
	},
	{
		name = "fall damage server: a trim on the wall splits no fall, landing on an edge is billed",
		run = function(s)
			local world = fakeServer(s, FOUR)
			world.floor = 40
			local body = world.join()
			for quarter = 0, 60 do -- the trim at every height, so that a sample is close to it
				world.stand(body, 1.5)
				body.humanoid.Health, body.humanoid.hits = 200, 0
				world.trim = 10 + quarter / 4
				world.fall(body, 0)
				expect(body.humanoid.hits == 1, `trim {world.trim}: {body.humanoid.hits} hits`)
				expect(near(body.humanoid.Health, 200 * (1 - 30 / 38), 0.01), `trim {world.trim}`)
				world.trim = nil
				world.floor = 40
			end

			world.stand(body, 1.5)
			body.humanoid.Health, body.humanoid.hits = 200, 0
			world.trim = 11
			world.floor = 0
			world.fall(body, 0, 11) -- stops on the edge, with nothing under the centre
			for _ = 1, 10 do
				world.tick()
			end
			expect(body.humanoid.hits == 1 and near(body.humanoid.Health, 100, 0.01), "edge")
			expect(#world.warnings == 0, world.warnings[1])
		end,
	},
	{
		name = "fall damage server: a hitch while running down stairs costs nothing, a fall in it does",
		run = function(s)
			for _, walked in ipairs({ true, false }) do
				local world = fakeServer(s, FOUR)
				world.floor = 100
				local body = world.join()
				world.stand(body, 1.5)
				for _ = 1, 10 do
					world.floor -= 1.5
					world.stand(body, STEP)
				end
				world.clock += 1
				world.floor -= if walked then 31.5 else 60
				world.stand(body, 0.5)
				expect(body.humanoid.Health == (if walked then 200 else 0), tostring(body.humanoid.Health))
			end
		end,
	},
	{
		name = "fall damage server: hurts by MaxHealth, kills from 48 studs, spares the hub",
		run = function(s)
			for _, case in ipairs({
				{ place = FOUR, height = 9, left = 200 },
				{ place = FOUR, height = 29, left = 100 },
				{ place = FOUR, height = 48, left = 0 },
				{ place = 1, height = 29, left = 100 },
				{ place = FOUR, race = "Human", height = 29, left = 100 },
				{ place = FOUR, race = "Nobody", height = 29, left = 100 },
				{ place = FOUR, race = "Elf", height = 13, left = 200 },
				{ place = FOUR, race = "Elf", height = 36, left = 200 * (1 - 17 / 38) },
				{ place = FOUR, race = "Elf", height = 64, left = 0 },
				{ place = FOUR, race = "Dwarf", height = 30, left = 200 * (1 - 17 / 38) },
				{ place = FOUR, race = "Dwarf", height = 54, left = 0 },
				{ place = FOUR, race = "Orc", height = 30, left = 200 * (1 - 23 / 38) },
				{ place = FOUR, race = "Orc", height = 44, left = 0 },
				{ place = HUB, height = 100, left = 200 },
			}) do
				local world = fakeServer(s, case.place)
				world.floor = case.height
				local body = world.join(case.race)
				world.stand(body, 1.5)
				world.fall(body, 0)
				world.stand(body, 0.5)
				expect(#world.warnings == 0, world.warnings[1])
				expect(
					near(body.humanoid.Health, case.left, 0.01),
					`{case.race} {case.height}: {body.humanoid.Health} left`
				)
				expect(body.humanoid.hits <= 1, "hurt once")
			end
		end,
	},
	{
		name = "fall damage server: water, a truss and a server move are safe, a dead body is left alone",
		run = function(s)
			local world = fakeServer(s, FOUR)
			world.floor = 100
			local body = world.join()
			world.stand(body, 1.5)
			world.water = 20
			world.fall(body, 5)
			expect(body.humanoid.Health == 200, "water")

			world.water = nil
			world.floor = 100
			world.stand(body, 1.5)
			world.registry.moved(body.character)
			world.fall(body, 0)
			expect(body.humanoid.Health == 200, "server move")

			world.floor = 100
			world.stand(body, 1.5)
			world.truss = true
			world.floor = 0
			for _ = 1, 10 do -- hangs on the truss in the air
				world.tick()
			end
			expect(body.humanoid.Health == 200, "truss")

			world.truss, world.floor = false, 100
			world.stand(body, 1.5)
			body.humanoid.Health = 0
			world.fall(body, 0)
			expect(body.humanoid.hits == 0 and #world.warnings == 0, "dead")
		end,
	},
	{
		name = "fall damage server: a leaving player drops its connections and is no longer sampled",
		run = function(s)
			local world = fakeServer(s, FOUR)
			world.floor = 100
			local body = world.join()
			world.stand(body, 1.5)
			world.players.PlayerRemoving.fire(body.player)
			expect(body.player.CharacterAdded.count() == 0 and body.player.CharacterRemoving.count() == 0)
			world.fall(body, 0)
			expect(body.humanoid.Health == 200 and #world.warnings == 0)
			expect(fakeServer(s, HUB).heartbeat.count() == 0, "nothing runs in the hub")
		end,
	},
	{
		name = "fall damage wiring: every server move of a player character announces itself first",
		run = function(s)
			for path, count in pairs({
				["src/server/RealmWorld.luau"] = 1,
				["src/server/FirstSuccessWorld.luau"] = 1,
				["src/server/HideoutBuilder.luau"] = 2,
				["src/server/EldoriaSettlement.server.luau"] = 1,
				["src/server/EldoriaPersistence.server.luau"] = 1,
			}) do
				local source = string.gsub(s.read(path), "\r", "")
				local _, moves = string.gsub(source, ":PivotTo%(", "")
				local _, announced = string.gsub(source, "FallDamage%.moved%([%w%.]+%)\n[^\n]*:PivotTo%(", "")
				expect(moves == count and announced == count, `{path}: {announced} of {moves}`)
			end
		end,
	},
}

return cases
