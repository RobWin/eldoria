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

-- What the guard's rays find around (x, 0) on a profile: at(x) returns height and slope in degrees, nil = nothing.
type Profile = (number) -> (number?, number?)
local function probes(at: Profile, x: number): (any, { any })
	local function probe(px: number): any
		local height, degrees = at(px)
		return if height then { up = up(degrees or 0), height = height } else false
	end
	local ring = {}
	for index = 0, 7 do
		ring[index + 1] = probe(x + 0.9 * math.cos(index * math.pi / 4))
	end
	return probe(x), ring
end
local function slope(degrees: number): Profile
	return function(x: number): (number?, number?)
		return x * math.tan(math.rad(degrees)), degrees
	end
end

-- One physics step; standing unless said otherwise.
local function jump(
	s: any,
	footing: any,
	feet: number,
	centre: any,
	ring: any,
	dt: number?,
	air: boolean?
): boolean
	return s.rules.mayJump(
		footing,
		{ dt = dt or 0.02, standing = not air, feet = feet, centre = centre, ring = ring }
	)
end

add("jump on stairs and paths, not on a steep face", function(s)
	for _, degrees in { 0, 33.8, 43.5, 44.3 } do
		local footing = s.rules.newFooting()
		for x = 0, 60, 0.32 do -- all the way up at 16 studs per second
			local centre, ring = probes(slope(degrees), x)
			expect(jump(s, footing, (centre :: any).height, centre, ring), degrees .. " must stay walkable")
		end
	end
	for _, degrees in { 51, 60, 75, 89 } do
		local centre, ring = probes(slope(degrees), 0)
		expect(not jump(s, s.rules.newFooting(), 0, centre, ring), degrees .. " is too steep")
	end
	for _, tread in { 1, 1.5, 2.5 } do
		local footing = s.rules.newFooting()
		for x = 0, 60, 0.32 do
			-- a stair of 44 degrees, with a wall on one side when the rays miss there
			local centre, ring = probes(function(px: number): (number?, number?)
				return math.floor(px / tread) * tread * 0.966, 0
			end, x)
			ring[2], ring[3], ring[4] = false, false, false
			expect(jump(s, footing, (centre :: any).height, centre, ring), "stair " .. tread .. " at " .. x)
		end
	end
end)

add("the edge of a platform is enough, air forbids nothing", function(s)
	local footing = s.rules.newFooting()
	s.rules.stand(footing, 0)
	local edge, ring = probes(function(x: number): (number?, number?)
		return if x <= 0.1 then 30 else nil, 0
	end, 0)
	jump(s, footing, 30, edge, ring, 1)
	expect(jump(s, footing, 30, edge, ring) and footing.base == 30, "edge")
	expect(jump(s, footing, 20, false, {}, nil, true), "air on the way down")
end)

add("ground is a new start only after standing on it", function(s)
	local footing = s.rules.newFooting()
	s.rules.stand(footing, 0)
	local centre, ring = probes(function(): (number?, number?)
		return 7, 0
	end, 0)
	for _ = 1, 50 do
		jump(s, footing, 8, centre, ring, nil, true)
	end
	expect(footing.base == 0, "seen in flight")
	expect(not jump(s, footing, 7, centre, ring), "just landed")
	expect(not jump(s, footing, 9.5, centre, ring, 1), "too far above it to stand on it")
	jump(s, footing, 7, centre, ring, s.rules.STAND_SECONDS)
	expect(jump(s, footing, 7, centre, ring) and footing.base == 7, "after a moment")
	local steep, steepRing = probes(slope(48), 0)
	jump(s, footing, 0, steep, steepRing, 5)
	expect(jump(s, footing, 0, steep, steepRing), "a slope of 48 degrees allows a jump at its foot")
	local above = probes(slope(48), 6)
	local _, aboveRing = probes(slope(48), 6)
	jump(s, footing, (above :: any).height, above, aboveRing, 5)
	expect(footing.base == 0, "but is no new start")
end)

-- Jump, land on the wall one jump higher, wait, jump again: how high does a character get?
local function hopped(s: any, at: Profile): number
	local footing, feet = s.rules.newFooting(), 0
	local flat, flatRing = probes(slope(0), 0)
	expect(jump(s, footing, 0, flat, flatRing, 1), "start on the ground")
	for _ = 1, 20 do
		local centre, ring = probes(function(x: number): (number?, number?)
			local height, degrees = at(x)
			return if height then feet + height else nil, degrees
		end, 0)
		jump(s, footing, feet, centre, ring, 1)
		if not jump(s, footing, feet, centre, ring) then
			break
		end
		feet += 7
	end
	return feet
end

add("no hop from ledge to ledge up a wall", function(s)
	for _, width in { 0.6, 1, 1.2 } do
		local high = hopped(s, function(x: number): (number?, number?)
			return if math.abs(x) <= width / 2 then 0 else nil, 0
		end)
		expect(high == 7, width .. " wide ledge: " .. high)
	end
	local rough = hopped(s, function(): (number?, number?)
		return nil, nil
	end)
	expect(rough == 7, "a contact beside the body that no ray finds: " .. rough)
	local shelf = hopped(s, function(x: number): (number?, number?)
		return if x > -0.8 then 0 else nil, 0
	end)
	expect(shelf > 100, "a ledge wide enough to stand on is a new start")
end)

add("poor footing at the same height still allows a jump", function(s)
	local footing = s.rules.newFooting()
	s.rules.stand(footing, 10)
	for _ = 1, 5 do -- from post to post
		expect(jump(s, footing, 12, { up = 1, height = 12 }, {}))
	end
	expect(not jump(s, footing, 14, { up = 1, height = 14 }, {}), "higher")
	expect(not jump(s, footing, 12, false, {}), "beside a wall even less")
	expect(jump(s, footing, 4, false, {}) and footing.base == 4, "slid down: starts there")
	expect(not jump(s, footing, 8, false, {}), "and not from further up")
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

-- The client script on a fake world. world.normal = ground at height world.ground, world.truss, world.columns(ix, iz) = terrain water.
local function guard(s: any): any
	local vector = {}
	local function vec(x: number, y: number, z: number): any
		return setmetatable({ X = x, Y = y, Z = z }, vector)
	end
	vector.__add = function(a: any, b: any): any
		return vec(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
	end
	local flat = column(8, nil)
	local world: any = { clock = 0, normal = up(0), ground = 11, truss = false }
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
				Running = "Running",
				RunningNoPhysics = "RunningNoPhysics",
				Landed = "Landed",
				Freefall = "Freefall",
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
			Gravity = 196.2,
			Raycast = function(_: any, _origin: any, _down: any): any
				return if world.normal
					then { Normal = { Y = world.normal }, Position = { Y = world.ground } }
					else nil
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
		function humanoid.ChangeState(self: any, state: string)
			self.state = state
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
		step(seconds or 0.2)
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

add("guard stops a jump high up a wall without ground, and starts anew in the water", function(s)
	local w = guard(s)
	local humanoid, root = w.spawn()
	w.step()
	w.normal, root.Position.Y = nil, 20
	w.step(0.01)
	expect(humanoid.enabled.Jumping == false, "6 studs above the ground")
	humanoid.state = "Swimming"
	w.step(0.01)
	humanoid.state = "Running"
	w.step(0.01)
	expect(humanoid.enabled.Jumping == true, "out of the water")
end)

add("guard ends the push of a jump along a wall", function(s)
	local w = guard(s)
	local humanoid, root = w.spawn()
	w.step()
	humanoid.state = "Jumping"
	local step, height, fresh = 1 / 60, 0, true
	for _ = 1, 60 do
		if humanoid.state == "Jumping" or fresh then
			root.AssemblyLinearVelocity.Y = 53 -- the engine, as long as it touches the wall and one step longer
			fresh = humanoid.state == "Jumping"
		else
			root.AssemblyLinearVelocity.Y -= 196.2 * step
		end
		w.step(step)
		height += math.max(0, root.AssemblyLinearVelocity.Y) * step
	end
	expect(humanoid.state == "Freefall" and height > 6 and height < 9.5, "height " .. height)
	root.AssemblyLinearVelocity.Y = 90
	w.step(step)
	expect(root.AssemblyLinearVelocity.Y == 90, "a push in free flight stays")
	humanoid.state = "Jumping"
	w.step(0.1) -- one slow frame must not stop a jump
	expect(humanoid.state == "Jumping" and root.AssemblyLinearVelocity.Y == 90, "the next jump starts anew")
end)

add("guard leaves a jump in the open alone", function(s)
	for _, rate in { 30, 60, 144, 240 } do
		for push = 1, 2 do -- frames at full speed: the take-off, and one more
			local w = guard(s)
			local humanoid, root = w.spawn()
			w.step()
			local step, speed = 1 / rate, 53
			humanoid.state = "Jumping"
			for frame = 1, rate // 4 do
				if frame > push then
					humanoid.state = "Freefall"
					speed -= 196.2 * step
				end
				root.AssemblyLinearVelocity.Y = speed
				w.step(step)
				expect(root.AssemblyLinearVelocity.Y == speed, rate .. " frames per second, frame " .. frame)
			end
		end
	end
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
	w.normal, w.ground = up(20), 11 - s.breath.REST_HEIGHT - 0.4
	w.step()
	expect(root.AssemblyLinearVelocity.Y == -s.breath.SINK_SPEED, "the bed is still too far away to rest")
	root.AssemblyLinearVelocity.Y = 3
	w.ground = 11 - s.breath.REST_HEIGHT + 0.1
	w.step()
	expect(root.AssemblyLinearVelocity.Y == 3, "walks out over the bed")
	w.normal = nil
	humanoid.state = "Running"
	w.step()
	expect(root.AssemblyLinearVelocity.Y == 3, "only in water")
end)

return cases
