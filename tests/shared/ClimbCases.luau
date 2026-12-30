--!strict
-- Tests for steep ground, ladders and falling water: ClimbRules (pure), and EldoriaClimbGuard.client on a fake world.
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "climb: " .. name, run = run })
end
local function expect(condition: any, message: string?)
	assert(condition, message or "expectation failed")
end
local function up(degrees: number): number
	return math.cos(math.rad(degrees))
end

-- A column of 7 cells from height 0; `surface` = height of the water on top of `bed`, nil = dry.
local function column(bed: number, surface: number?): { any }
	local cells = {}
	for index = 1, 7 do
		local low = (index - 1) * 4
		local solid = math.clamp((bed - low) / 4, 0, 1)
		local water = if surface ~= nil and solid < 1 then math.clamp((surface - low) / 4, 0, 1) else 0
		table.insert(cells, { low = low, solid = solid, water = water })
	end
	return cells
end
local function around(first: { any }, others: { any }): { { any } }
	local list = { first }
	for _ = 1, 7 do
		table.insert(list, others)
	end
	return list
end

add("jump on stairs and paths, not on a steep face", function(s)
	for _, degrees in { 0, 33.8, 43.5, 44.3, 49 } do
		expect(s.rules.mayJump({ up(degrees) }), degrees .. " must stay walkable")
	end
	for _, degrees in { 51, 60, 75, 89 } do
		expect(not s.rules.mayJump({ up(degrees), up(degrees) }), degrees .. " is too steep")
	end
end)

add("one flat spot under the feet is enough, air forbids nothing", function(s)
	expect(s.rules.mayJump({ up(70), up(5), up(70) }), "edge of a flat place")
	expect(s.rules.mayJump({}), "air")
end)

add("calm water does not fall", function(s)
	local lake = column(4, 18)
	expect(not s.rules.fallingWater({ own = lake, around = around(lake, lake) }, 10), "lake")
	expect(not s.rules.fallingWater({ own = lake, around = around(column(26, nil), lake) }, 10), "bank")
	expect(not s.rules.fallingWater({ own = lake, around = around(column(4, 16.5), lake) }, 10), "river")
	expect(
		not s.rules.fallingWater({ own = lake, around = around(column(12, nil), lake) }, 10),
		"low rim of parts"
	)
	expect(
		not s.rules.fallingWater({ own = column(4, nil), around = around(lake, lake) }, 10),
		"no water here"
	)
end)

add("water that drops to its neighbour falls", function(s)
	local rock, fall, pool = column(28, nil), column(0, 24), column(0, 6)
	expect(s.rules.fallingWater({ own = fall, around = around(pool, rock) }, 14), "above a pool")
	expect(s.rules.fallingWater({ own = fall, around = around(column(0, nil), rock) }, 14), "beside open air")
	expect(s.rules.fallingWater({ own = fall, around = around(column(12, 18), rock) }, 18), "steep rapid")
	expect(
		not s.rules.fallingWater({ own = pool, around = around(fall, pool) }, 3),
		"the pool below stays calm"
	)
end)

-- The client script on a fake world. world.normal = ground, world.truss, world.columns(ix, iz) = terrain water.
local function guard(s: any): any
	local vector = {}
	local function vec(x: number, y: number, z: number): any
		return setmetatable({ X = x, Y = y, Z = z }, vector)
	end
	vector.__add = function(a: any, b: any): any
		return vec(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
	end
	local flat = column(8, nil)
	local world: any = { clock = 0, normal = up(0), truss = false }
	function world.columns(_ix: number, _iz: number): { any }
		return flat
	end
	local step: any = nil
	local connected = true
	local player: any = {}
	local services: any = {
		Players = { LocalPlayer = player },
		ReplicatedStorage = {
			WaitForChild = function(): any
				return {
					WaitForChild = function(_: any, name: string): any
						expect(name == "ClimbRules" or name == "BreathRules", name)
						return if name == "ClimbRules" then s.rules else s.breath
					end,
				}
			end,
		},
		RunService = {
			PreSimulation = {
				Connect = function(_: any, handler: any): any
					step = handler
					return {
						Disconnect = function()
							connected = false
						end,
					}
				end,
			},
		},
	}
	local destroying: any = nil
	local function params(): any
		return {}
	end
	s.load("src/client/EldoriaClimbGuard.client.luau", {
		game = {
			GetService = function(_: any, name: string): any
				return services[name]
			end,
		},
		script = {
			Destroying = {
				Once = function(_: any, handler: any)
					destroying = handler
				end,
			},
		},
		require = function(module: any): any
			return module
		end,
		os = {
			clock = function(): number
				return world.clock
			end,
		},
		Enum = {
			HumanoidStateType = {
				Swimming = "Swimming",
				Climbing = "Climbing",
				Seated = "Seated",
				Jumping = "Jumping",
			},
			RaycastFilterType = { Exclude = 1 },
		},
		RaycastParams = { new = params },
		OverlapParams = { new = params },
		Vector3 = { new = vec, zero = vec(0, 0, 0) },
		Region3 = {
			new = function(low: any, high: any): any
				return { low = low, high = high }
			end,
		},
		workspace = {
			Raycast = function(_: any, _origin: any, _down: any): any
				return if world.normal then { Normal = { Y = world.normal } } else nil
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
				ReadVoxelChannels = function(_: any, region: any, cell: number): any
					world.reads = (world.reads or 0) + 1
					expect(region.low.X % 4 == 0 and region.low.Y % 4 == 0 and region.low.Z % 4 == 0, "grid")
					expect(region.high.X - region.low.X == 12 and cell == 4, "size")
					local liquid, solid = {}, {}
					for ix = 1, 3 do
						liquid[ix], solid[ix] = {}, {}
						for iy = 1, (region.high.Y - region.low.Y) / 4 do
							liquid[ix][iy], solid[ix][iy] = {}, {}
							for iz = 1, 3 do
								local at = world.columns(ix, iz)[region.low.Y / 4 + iy]
								liquid[ix][iy][iz] = if at then at.water else 0
								solid[ix][iy][iz] = if at then at.solid else 0
							end
						end
					end
					return { LiquidOccupancy = liquid, SolidOccupancy = solid }
				end,
			},
		},
	})
	function world.spawn(): (any, any)
		local humanoid: any =
			{ Health = 100, HipHeight = 2, MaxSlopeAngle = 89, state = "Running", enabled = {} }
		function humanoid.GetState(self: any): string
			return self.state
		end
		function humanoid.SetStateEnabled(self: any, state: string, on: boolean)
			self.enabled[state] = on
		end
		local root: any =
			{ Position = vec(2, 14, 2), Size = vec(2, 2, 1), AssemblyLinearVelocity = vec(3, 20, 5) }
		player.Character = {
			GetAttribute = function(_: any, name: string): any
				return if name == s.breath.SINK_ATTRIBUTE then world.sinking else nil
			end,
			FindFirstChildOfClass = function(): any
				return humanoid
			end,
			FindFirstChild = function(): any
				return root
			end,
		}
		return humanoid, root
	end
	function world.step(seconds: number?)
		world.clock += seconds or 0.2
		step()
	end
	function world.stop(): boolean
		destroying()
		return not connected
	end
	return world
end

add("guard sets the slope limit on every new character", function(s)
	local w = guard(s)
	w.step() -- no character yet
	expect(w.spawn().MaxSlopeAngle == 89)
	for _ = 1, 2 do
		local humanoid = w.spawn()
		w.step()
		expect(humanoid.MaxSlopeAngle == s.rules.MAX_SLOPE, "limit")
	end
	expect(w.stop(), "disconnected")
end)

add("guard stops jumps on a steep face and gives them back", function(s)
	local w = guard(s)
	local humanoid = w.spawn()
	w.step()
	expect(humanoid.enabled.Jumping ~= false, "flat ground")
	w.normal = up(65)
	w.step(0.01)
	expect(humanoid.enabled.Jumping == false, "steep")
	for _, state in { "Swimming", "Climbing", "Seated" } do
		humanoid.state = state
		w.step(0.01)
		expect(humanoid.enabled.Jumping == true, state .. " may always jump off")
		humanoid.state = "Running"
		w.step(0.01)
		expect(humanoid.enabled.Jumping == false, "steep again")
	end
	w.normal = up(20)
	w.step(0.01)
	expect(humanoid.enabled.Jumping == true, "walkable again")
end)

add("guard allows climbing only at a truss", function(s)
	local w = guard(s)
	local humanoid = w.spawn()
	w.step()
	expect(humanoid.enabled.Climbing == false, "no ladder")
	w.truss = true
	w.step()
	expect(humanoid.enabled.Climbing == true, "ladder")
end)

add("guard carries a swimmer down a fall, not in a lake", function(s)
	local w = guard(s)
	local humanoid, root = w.spawn()
	local rock, fall, pool = column(28, nil), column(0, 24), column(0, 6)
	function w.columns(ix: number, iz: number): { any }
		return if ix == 2 and iz == 2 then fall elseif iz == 3 then pool else rock
	end
	w.step()
	expect(w.reads == nil and root.AssemblyLinearVelocity.Y == 20, "only swimmers")
	humanoid.state = "Swimming"
	w.step()
	local v = root.AssemblyLinearVelocity
	expect(v.Y == -s.rules.CARRY_SPEED and v.X == 3 and v.Z == 5, "carried down, free sideways")
	root.AssemblyLinearVelocity.Y = -40
	w.step(0.01)
	expect(root.AssemblyLinearVelocity.Y == -40, "a faster fall is not slowed down")
	expect(w.reads == 1, "terrain is not read in every step")
	pool, rock = fall, fall -- water on every side
	root.AssemblyLinearVelocity.Y = 20
	w.step()
	expect(root.AssemblyLinearVelocity.Y == 20, "lake")
end)

add("guard lets a swimmer without Energy sink until ground is close", function(s)
	local w = guard(s)
	local humanoid, root = w.spawn()
	humanoid.state = "Swimming"
	w.normal = nil
	w.step()
	expect(root.AssemblyLinearVelocity.Y == 20, "strong enough")
	w.sinking = true
	w.step()
	expect(root.AssemblyLinearVelocity.Y == -s.breath.SINK_SPEED, "sinks")
	root.AssemblyLinearVelocity.Y = 3
	w.normal = up(20)
	w.step()
	expect(root.AssemblyLinearVelocity.Y == 3, "walks out over the bed")
	w.normal = nil
	humanoid.state = "Running"
	w.step()
	expect(root.AssemblyLinearVelocity.Y == 3, "only in water")
end)

return cases
