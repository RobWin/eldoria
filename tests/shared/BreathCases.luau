--!strict
-- Tests for air and swimming: BreathRules (pure), and EldoriaBreath.server with the real WaterProbe on a fake world.
type Case = { name: string, run: (any) -> () }

local UNIVERSE, HUB, FOUR = 10791440766, 139294693100935, 76842038277632
local STEP = 0.1

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "breath: " .. name, run = run })
end
local function expect(condition: any, message: string?)
	assert(condition, message or "expectation failed")
end
local function near(a: number, b: number, tolerance: number?): boolean
	return math.abs(a - b) <= (tolerance or 1e-6)
end

-- Runs the rules for some seconds and adds up cost and damage.
local function run(
	rules: any,
	state: any,
	seconds: number,
	head: boolean,
	swimming: boolean
): (number, number)
	local cost, damage = 0, 0
	for _ = 1, math.floor(seconds / STEP + 0.5) do
		local out = rules.step(state, { dt = STEP, head = head, swimming = swimming })
		cost += out.cost
		damage += out.damage
	end
	return cost, damage
end

add("air lasts its time under water, then every second hurts", function(s)
	local state = s.rules.new()
	local _, early = run(s.rules, state, s.rules.AIR_SECONDS - 0.2, true, true)
	expect(early == 0 and state.air > 0, "no damage while there is air")
	local _, late = run(s.rules, state, 5.3, true, true)
	expect(near(late, 5 * s.rules.DAMAGE), "five hits, got " .. late)
end)

add("above water damage stops and the air refills", function(s)
	local state = s.rules.new()
	run(s.rules, state, 20, true, true)
	local _, damage = run(s.rules, state, 2, false, true)
	expect(damage == 0 and near(state.air, 0.5), "half after two seconds")
	run(s.rules, state, 3, false, false)
	expect(state.air == 1 and s.rules.shown(state) == nil, "full, no bar")
end)

add("wading costs nothing, swimming costs Energy", function(s)
	local state = s.rules.new()
	expect(run(s.rules, state, 60, false, false) == 0 and state.air == 1, "wading")
	expect(near(run(s.rules, state, 10, false, true), 10 * s.rules.SWIM_COST), "swimming")
	expect(state.air == 1, "the surface costs no air")
end)

add("without Energy the swimmer sinks and loses air, also with the head up", function(s)
	local state = s.rules.new()
	expect(not s.rules.exhausted(state, true, 1) and s.rules.exhausted(state, true, 0), "at zero")
	run(s.rules, state, 3, false, true)
	expect(near(state.air, 1 - 3 / s.rules.AIR_SECONDS), "air")
	expect(s.rules.exhausted(state, true, s.rules.RECOVERED - 1), "a little Energy is not enough")
	expect(not s.rules.exhausted(state, true, s.rules.RECOVERED), "recovered")
	s.rules.exhausted(state, true, 0)
	expect(not s.rules.exhausted(state, false, 0), "out of the water")
	expect(not s.rules.exhausted(state, true, nil), "no Energy system")
end)

add("who sank stays tired in the water until rested", function(s)
	local state = s.rules.new()
	s.rules.exhausted(state, true, 5)
	expect(not state.tired, "low, but never sank")
	s.rules.exhausted(state, true, 0)
	s.rules.exhausted(state, true, s.rules.RECOVERED)
	expect(state.tired and not state.sinking, "swims again, no sprint yet")
	s.rules.exhausted(state, true, s.rules.RESTED)
	expect(not state.tired, "rested")
	s.rules.exhausted(state, true, 0)
	s.rules.exhausted(state, false, 5)
	expect(not state.tired, "on land")
end)

add("one long step costs at most half a second", function(s)
	local state = s.rules.new()
	s.rules.step(state, { dt = 30, head = true, swimming = true })
	expect(near(state.air, 1 - 0.5 / s.rules.AIR_SECONDS))
end)

add("the shown share is 0 only without air", function(s)
	expect(s.rules.shown({ air = 0.001 }) == 0.05 and s.rules.shown({ air = 0 }) == 0)
end)

-- Flat bed at height 0, water up to world.water.
local function server(s: any, placeId: number): any
	local vector = {}
	local function vec(x: number, y: number, z: number): any
		return setmetatable({ X = x, Y = y, Z = z }, vector)
	end
	vector.__add = function(a: any, b: any): any
		return vec(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
	end
	vector.__sub = function(a: any, b: any): any
		return vec(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
	end
	local world: any = { water = 22, players = {}, energy = {}, warnings = {}, heartbeat = nil, leave = nil }
	local eldoria: any = { PlaceConfig = s.placeConfig, BreathRules = s.rules }
	function eldoria.WaitForChild(_: any, name: string): any
		return eldoria[name]
	end
	local services: any = {
		Players = {
			GetPlayers = function(): any
				return world.players
			end,
			PlayerRemoving = {
				Connect = function(_: any, handler: any)
					world.leave = handler
				end,
			},
		},
		RunService = {
			Heartbeat = {
				Connect = function(_: any, handler: any)
					world.heartbeat = handler
				end,
			},
		},
		ReplicatedStorage = {
			WaitForChild = function(): any
				return eldoria
			end,
		},
	}
	local siblings: any = {
		EldoriaSurvivorCorePort = {
			drainEnergy = function(player: any, amount: number): number?
				local left = world.energy[player]
				if left ~= nil then
					world.energy[player] = math.max(0, left - amount)
				end
				return world.energy[player]
			end,
		},
	}
	local environment: any = {
		game = {
			PlaceId = placeId,
			GameId = UNIVERSE,
			GetService = function(_: any, name: string): any
				return services[name]
			end,
		},
		script = { Parent = siblings },
		require = function(module: any): any
			return module
		end,
		warn = function(message: string)
			table.insert(world.warnings, message)
		end,
		Enum = { RaycastFilterType = { Exclude = 1 } },
		RaycastParams = {
			new = function(): any
				return {}
			end,
		},
		Vector3 = { new = vec },
		Region3 = {
			new = function(low: any): any
				return low
			end,
		},
		workspace = {
			Raycast = function(_: any, origin: any, down: any): any
				return if origin.Y + down.Y <= 0 then {} else nil
			end,
			Terrain = {
				ReadVoxelChannels = function(_: any, low: any): any
					return { LiquidOccupancy = { { { math.clamp((world.water - low.Y) / 4, 0, 1) } } } }
				end,
			},
		},
	}
	siblings.WaterProbe = s.load("src/server/WaterProbe.luau", environment)
	s.load("src/server/EldoriaBreath.server.luau", environment)

	-- A character whose root is at height y: feet 3 lower, top of the head 2.1 higher.
	function world.spawn(player: any, y: number): any
		local body: any = { attributes = {} }
		body.humanoid = { MaxHealth = 200, Health = 200, HipHeight = 2 }
		function body.humanoid.TakeDamage(self: any, amount: number)
			self.Health -= amount
		end
		function body.at(height: number)
			body.root = { Position = vec(0, height, 0), Size = vec(2, 2, 1) }
			body.head = { Position = vec(0, height + 1.5, 0), Size = vec(1.2, 1.2, 1.2) }
		end
		body.at(y)
		player.Character = {
			GetAttribute = function(_: any, name: string): any
				return body.attributes[name]
			end,
			SetAttribute = function(_: any, name: string, value: any)
				body.attributes[name] = value
			end,
			FindFirstChildOfClass = function(): any
				return body.humanoid
			end,
			FindFirstChild = function(_: any, name: string): any
				return if name == "Head" then body.head else body.root
			end,
		}
		return body
	end
	function world.join(y: number): (any, any)
		local player = {}
		table.insert(world.players, player)
		world.energy[player] = 100
		return world.spawn(player, y), player
	end
	function world.run(seconds: number)
		for _ = 1, math.floor(seconds / STEP + 0.5) do
			world.heartbeat(STEP + 1e-9)
		end
		expect(#world.warnings == 0, world.warnings[1])
	end
	return world
end

add("server: a diver loses air, then health, and can die", function(s)
	local w = server(s, FOUR)
	local body = w.join(10)
	w.run(7.5)
	expect(near(body.attributes.EldoriaAir, 0.5, 0.051) and body.humanoid.Health == 200, "half")
	w.run(9)
	expect(
		body.attributes.EldoriaAir == 0 and body.humanoid.Health == 180,
		"first hit " .. body.humanoid.Health
	)
	w.run(12)
	expect(body.humanoid.Health == 0, "dead, and not hurt after that: " .. body.humanoid.Health)
end)

add("server: each player has their own air, a new character starts full", function(s)
	local w = server(s, FOUR)
	local diver, player = w.join(10)
	local walker = w.join(40)
	w.run(5)
	expect(diver.attributes.EldoriaAir < 1 and walker.attributes.EldoriaAir == nil, "own air")
	local again = w.spawn(player, 40)
	w.run(0.1)
	expect(again.attributes.EldoriaAir == nil, "new life")
	w.leave(player)
end)

add("server: the surface costs Energy, then the swimmer sinks", function(s)
	local w = server(s, FOUR)
	local body, player = w.join(21) -- the head is out, the hips are in
	w.run(10)
	expect(near(w.energy[player], 80, 0.01) and body.attributes.EldoriaAir == nil, "Energy, no air")
	expect(body.attributes.EldoriaSinking == nil, "still strong")
	w.run(41)
	expect(
		body.attributes.EldoriaSinking == true and body.attributes.EldoriaAir < 1,
		"a client that stays up loses air"
	)
	body.at(40)
	w.run(5)
	expect(body.attributes.EldoriaSinking == nil and body.attributes.EldoriaAir == nil, "on land")
end)

add("server: standing in shallow water costs nothing", function(s)
	local w = server(s, FOUR)
	w.water = 3
	local body, player = w.join(3)
	w.run(30)
	expect(w.energy[player] == 100 and body.attributes.EldoriaAir == nil)
end)

add("server: a tired swimmer over the bed pays nothing and may recover", function(s)
	expect(s.rules.REST_HEIGHT < s.rules.FOOTING_HEIGHT, "where the client rests, the server sees footing")
	local w = server(s, FOUR)
	local body, player = w.join(10)
	w.energy[player] = 0
	w.run(0.2)
	expect(body.attributes.EldoriaSinking == true and body.attributes.EldoriaWaterFooting == nil, "deep")
	body.at(3 + s.rules.REST_HEIGHT) -- feet this far above the bed
	w.run(0.2)
	expect(body.attributes.EldoriaWaterFooting == true, "footing")
	w.energy[player] = s.rules.RECOVERED -- what the vendor Movement gives back there
	w.run(0.2)
	expect(w.energy[player] == s.rules.RECOVERED and body.attributes.EldoriaSinking == nil, "swims again")
	expect(body.attributes.EldoriaTired == true, "still tired")
	body.at(40)
	w.run(0.2)
	expect(body.attributes.EldoriaWaterFooting == nil and body.attributes.EldoriaTired == nil, "on land")
end)

add("server: a tired swimmer who loses the ground for a moment is not charged", function(s)
	local w = server(s, FOUR)
	local body, player = w.join(10)
	w.energy[player] = 0
	w.run(0.2)
	w.energy[player] = 5
	for _ = 1, 5 do
		body.at(3 + s.rules.TIRED_FOOTING_HEIGHT - 0.5)
		w.run(0.2)
		expect(body.attributes.EldoriaWaterFooting == true, "bobs up")
		body.at(10)
		w.run(0.2)
		expect(body.attributes.EldoriaWaterFooting == nil, "too high")
	end
	expect(w.energy[player] == 5 and body.attributes.EldoriaSinking == true, "keeps what came back")
end)

add("server: without the Energy system nobody sinks", function(s)
	local w = server(s, FOUR)
	local body, player = w.join(21)
	w.energy[player] = nil
	w.run(60)
	expect(body.attributes.EldoriaSinking == nil and body.humanoid.Health == 200)
end)

add("server: off in the hub", function(s)
	expect(server(s, HUB).heartbeat == nil)
end)

return cases
