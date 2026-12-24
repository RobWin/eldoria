--!strict
-- B1: the pure arc simulation (vendor systems/Ballistics.luau), its use by the REAL vendor Combat.luau, and the
-- ammoDrag data path (ItemData -> SurvivorCoreAdapter -> Combat). Lune only: fake raycasts, no Studio run.
-- Subject: { ballistics, newCombat, newArcher, Vector3 = Lune Vector3, adapter = SurvivorCoreAdapter,
-- items = ItemData.Items, ranged = RangedWeapon, read = readFile }.
type Case = { name: string, run: (any) -> () }
type Ray = { from: any, segment: any }

local MODULE = "src/shared/SurvivorCore/systems/Ballistics.luau"
local COMBAT = "src/shared/SurvivorCore/systems/Combat.luau"

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(actual: number, wanted: number, tolerance: number, message: string)
	-- Written so that NaN fails.
	if not (math.abs(actual - wanted) <= tolerance) then
		error(`{message}: got {actual}, wanted {wanted} +- {tolerance}`, 2)
	end
end

-- Exact, component by component.
local function same(a: any, b: any): boolean
	return a.X == b.X and a.Y == b.Y and a.Z == b.Z
end

local function direction(s: any, pitchDegrees: number, yawDegrees: number?): any
	local pitch, yaw = math.rad(pitchDegrees), math.rad(yawDegrees or 0)
	return s.Vector3.new(math.cos(pitch) * math.cos(yaw), math.sin(pitch), math.cos(pitch) * math.sin(yaw))
end

-- A raycast against an optional floor (y) and an optional wall (x), which records every ray.
local function newWorld(floorY: number?, wallX: number?): any
	local world = { rays = {} :: { Ray } }
	function world.raycast(from: any, segment: any): any
		table.insert(world.rays, { from = from, segment = segment })
		local best: number? = nil
		if floorY ~= nil and from.Y >= floorY and from.Y + segment.Y < floorY then
			best = (floorY - from.Y) / segment.Y
		end
		if wallX ~= nil and from.X <= wallX and from.X + segment.X > wallX then
			local t = (wallX - from.X) / segment.X
			best = if best ~= nil then math.min(best, t) else t
		end
		if best == nil then
			return nil
		end
		return { Position = from + segment * best, Instance = "surface" }
	end
	return world
end

-- The loop of simulateArrow before B1 (Combat.luau at 54c5467), verbatim except for the injected raycast and
-- the raw result in place of the Humanoid lookup. The reference of the differential test: do not "improve" it.
local function oldSimulate(
	s: any,
	raycast: any,
	origin: any,
	dir: any,
	speed: number,
	gravity: number,
	maxRange: number,
	step: number
): (any, any, { any })
	local Vector3 = s.Vector3
	local path: { any } = { origin }
	local waypointEvery = 10 -- studs between recorded visual waypoints
	local lastRecord = 0
	local pos = origin
	local vel = dir.Unit * math.max(1, speed)
	local g = Vector3.new(0, -gravity, 0)
	local traveled = 0
	while traveled < maxRange do
		local dt = step / math.max(1, speed)
		local nextPos = pos + vel * dt + 0.5 * g * dt * dt
		vel = vel + g * dt
		local seg = nextPos - pos
		local result = raycast(pos, seg)
		if result then
			table.insert(path, result.Position)
			return result, result.Position, path
		end
		pos = nextPos
		traveled += seg.Magnitude
		if traveled - lastRecord >= waypointEvery then
			table.insert(path, pos)
			lastRecord = traveled
		end
	end
	table.insert(path, pos)
	return nil, pos, path
end

-- Deterministic pseudo random numbers (LCG), so a failure can be repeated.
local function newRandom(seed: number): (number, number) -> number
	local state = seed
	return function(low: number, high: number): number
		state = (state * 1103515245 + 12345) % 2147483648
		return low + (high - low) * (state / 2147483648)
	end
end

-- Every fireable bow with every ammo item, as registry defs: today's fixed pairs and the ones a later ammo
-- selection could make.
local function realPairs(s: any): { { bow: any, ammo: any } }
	local bows, ammos, pairsOut = {}, {}, {}
	for _, def in ipairs((s.adapter.toItemDefs(s.items))) do
		if def.weaponKind == "bow" then
			table.insert(bows, def)
		elseif def.eldoriaType == "Ammo" then
			table.insert(ammos, def)
		end
	end
	expect(#bows >= 2 and #ammos >= 4, "the real bows and ammo are found")
	for _, bow in ipairs(bows) do
		for _, ammo in ipairs(ammos) do
			table.insert(pairsOut, { bow = bow, ammo = ammo })
		end
	end
	return pairsOut
end

local function expectMissAtOrigin(s: any, label: string, origin: any, args: { any })
	local world = newWorld(-1, 1)
	local result, position, path =
		s.ballistics.simulate(world.raycast, origin, args[1], args[2], args[3], args[4], args[5], args[6])
	expect(result == nil, label .. ": a miss")
	expect(#world.rays == 0, label .. ": no raycast")
	expect(rawequal(position, origin) or same(position, origin), label .. ": at the origin")
	expect(#path == 2, label .. ": closed path, got " .. #path)
end

local cases: { Case } = {
	{
		name = "Ballistics: without drag the module equals the old Combat loop exactly (1200 random shots)",
		run = function(s)
			local random = newRandom(20261223)
			local hits, misses, steep, weak, fine = 0, 0, 0, 0, 0
			for i = 1, 1200 do
				local isSteep = i % 3 == 0
				local pitch = if isSteep then random(60, 90) else random(-90, 90)
				local drawScale = if i % 4 == 0 then 0.3 else random(0.3, 1)
				local step = if i % 5 < 2 then 1 else random(1, 8)
				-- A few speeds below 1 reach the floor of the speed.
				local speed = (if i % 50 == 0 then 0.5 else random(20, 1000)) * drawScale
				local gravity = 80 * (if i % 7 == 0 then 0 else random(0.05, 3))
				local maxRange = random(5, 300)
				local origin = s.Vector3.new(random(-500, 500), random(0, 200), random(-500, 500))
				local dir = direction(s, pitch, random(0, 360)) * random(0.5, 20)
				local floorY = if i % 2 == 0 then origin.Y - random(0, 60) else nil
				local wallX = if i % 3 == 1 then origin.X + random(0, 200) else nil

				local oldWorld, newWorldRec = newWorld(floorY, wallX), newWorld(floorY, wallX)
				local oldResult, oldPosition, oldPath =
					oldSimulate(s, oldWorld.raycast, origin, dir, speed, gravity, maxRange, step)
				-- nil and 0 both mean no drag.
				local dragK = if i % 2 == 0 then 0 else nil
				local result, position, path = s.ballistics.simulate(
					newWorldRec.raycast,
					origin,
					dir,
					speed,
					gravity,
					maxRange,
					step,
					dragK
				)
				local label = "shot " .. i
				expect((result == nil) == (oldResult == nil), label .. ": hit or miss")
				expect(same(position, oldPosition), label .. ": impact")
				expect(#path == #oldPath, label .. ": waypoint count")
				for index, point in ipairs(oldPath) do
					expect(same(path[index], point), label .. ": waypoint " .. index)
				end
				expect(#newWorldRec.rays == #oldWorld.rays, label .. ": raycast count")
				for index, ray in ipairs(oldWorld.rays) do
					local other = newWorldRec.rays[index]
					expect(
						same(other.from, ray.from) and same(other.segment, ray.segment),
						label .. ": ray " .. index
					)
				end
				hits += if result then 1 else 0
				misses += if result then 0 else 1
				steep += if isSteep then 1 else 0
				weak += if drawScale == 0.3 then 1 else 0
				fine += if step == 1 then 1 else 0
			end
			expect(hits > 200 and misses > 200, `hits {hits} and misses {misses} are both covered`)
			expect(
				steep == 400 and weak == 300 and fine > 400,
				"steep, weak and fine-stepped shots are covered"
			)
		end,
	},
	{
		name = "Ballistics: without drag apex and range match the closed form",
		run = function(s)
			local speed, gravity, step = 100, 80, 1
			local dt = step / speed
			for _, pitch in ipairs({ 20, 45, 70 }) do
				local vx = speed * math.cos(math.rad(pitch))
				local vy = speed * math.sin(math.rad(pitch))
				local world = newWorld(0, nil)
				local result, position = s.ballistics.simulate(
					world.raycast,
					s.Vector3.new(0, 0, 0),
					direction(s, pitch),
					speed,
					gravity,
					1000,
					step
				)
				local apex = 0
				for _, ray in ipairs(world.rays) do
					apex = math.max(apex, ray.from.Y)
				end
				-- The points lie on the parabola; the sampled apex is at most half a step beside the real one.
				local apexError = gravity * dt * dt / 8
				near(apex, vy * vy / (2 * gravity), apexError + 1e-3, `apex at pitch {pitch}`)
				expect(result ~= nil, "the arc comes down on the floor")
				-- The chord of the last step cuts the parabola by the same height.
				local rangeError = apexError * vx / vy
				near(position.X, 2 * vx * vy / gravity, rangeError + 1e-2, `range at pitch {pitch}`)
			end
		end,
	},
	{
		name = "Ballistics: with drag the speed after x studs is v0 * exp(-k * x), for any step size",
		run = function(s)
			for _, k in ipairs({ 0.0005, 0.001, 0.01 }) do
				for _, step in ipairs({ 1, 4, 8 }) do
					local speed = 180
					local dt = step / speed
					local world = newWorld()
					-- Gravity 0: the only force is the drag.
					s.ballistics.simulate(
						world.raycast,
						s.Vector3.new(0, 0, 0),
						direction(s, 0),
						speed,
						0,
						300,
						step,
						k
					)
					for index, ray in ipairs(world.rays) do
						local wanted = speed * math.exp(-k * ray.from.X)
						local actual = ray.segment.Magnitude / dt
						near(actual, wanted, wanted * 1e-3, `k {k}, step {step}, ray {index}`)
					end
					expect(world.rays[#world.rays].from.X > 290, "the whole range is flown")
				end
			end
		end,
	},
	{
		name = "Ballistics: drag lowers the arc, keeps the rays contiguous and ignores a negative value",
		run = function(s)
			local function heightAtWall(k: number?): (number, any)
				local world = newWorld(nil, 200)
				local result, position = s.ballistics.simulate(
					world.raycast,
					s.Vector3.new(0, 0, 0),
					direction(s, 10),
					180,
					80,
					300,
					4,
					k
				)
				expect(result ~= nil, "the wall is hit")
				return position.Y, world
			end
			local free = heightAtWall(0)
			local light, world = heightAtWall(0.001)
			local heavy = heightAtWall(0.003)
			expect(light < free and heavy < light, "more drag, more drop")
			expect(heightAtWall(-0.01) == free, "a negative drag never speeds a shot up")
			for index = 2, #world.rays do
				local last = world.rays[index - 1]
				expect(same(world.rays[index].from, last.from + last.segment), "contiguous ray " .. index)
			end
		end,
	},
	{
		name = "Ballistics: the first hit is returned raw and ends the flight",
		run = function(s)
			local hit = { Position = s.Vector3.new(8, 1, 0), Instance = {} }
			local rays = 0
			local result, position, path = s.ballistics.simulate(function()
				rays += 1
				return if rays == 3 then hit else nil
			end, s.Vector3.new(0, 0, 0), direction(s, 0), 180, 80, 300, 4, 0.001)
			expect(rawequal(result, hit), "the raycast result itself")
			expect(rays == 3, "no raycast after the hit")
			expect(
				same(position, hit.Position) and same(path[#path], hit.Position),
				"path ends at the impact"
			)
		end,
	},
	{
		name = "Ballistics: running out of steps is a miss at the last position with a closed path",
		run = function(s)
			local B = s.ballistics
			local function flight(speed: number, maxRange: number, step: number, k: number): number
				local world = newWorld()
				local result, position, path = B.simulate(
					world.raycast,
					s.Vector3.new(0, 0, 0),
					direction(s, 90),
					speed,
					80,
					maxRange,
					step,
					k
				)
				local last = world.rays[#world.rays]
				expect(result == nil, "a miss")
				expect(same(position, last.from + last.segment), "the last position reached")
				expect(same(path[#path], position), "closed path")
				return #world.rays
			end
			-- The absolute stop: a range no shot can fly.
			expect(flight(180, 1e9, 4, 0) == B.MAX_STEPS, "a huge range stops at MAX_STEPS")
			expect(flight(180, 1e300, 1e-300, 0) == B.MAX_STEPS, "an infinite ratio stops too")
			-- The relative stop: drag far beyond the validated range and speed.
			local cap = B.stepCap(1000, 4)
			expect(cap == B.STEP_FACTOR * 250 and cap < B.MAX_STEPS, "the relative cap is the smaller one")
			expect(flight(5000, 1000, 4, 0.01) == cap, "extreme drag stops at the relative cap")
		end,
	},
	{
		name = "Ballistics: the step cap belongs to the adapter bounds and leaves room at the drag limit",
		run = function(s)
			local B, A = s.ballistics, s.adapter
			expect(A.AMMO_MAX_DRAG == 0.01, "the cap derivation assumes ammoDrag <= 0.01")
			expect(A.BOW_MAX_RANGE == 300, "the cap derivation assumes a range <= 300")
			expect(
				B.MAX_STEPS == B.STEP_FACTOR * A.BOW_MAX_RANGE,
				"MAX_STEPS = factor * range / smallest step"
			)
			-- The documented hard cases, straight up at the drag limit: speed 1000, and the worst b (17.5).
			local worst = 17.5 / math.sqrt(A.AMMO_MAX_DRAG / 80)
			for _, speed in ipairs({ A.BOW_MAX_PROJECTILE_SPEED, worst }) do
				local world = newWorld()
				local up = direction(s, 90)
				B.simulate(world.raycast, s.Vector3.new(0, 0, 0), up, speed, 80, 300, 4, A.AMMO_MAX_DRAG)
				local ratio = #world.rays / (300 / 4)
				expect(ratio > 9 and ratio < 12.5, `speed {speed} needs {ratio} times the flat step count`)
			end
		end,
	},
	{
		name = "Ballistics: no real bow and ammo pair comes near the step cap",
		run = function(s)
			local B, A = s.ballistics, s.adapter
			local function worstShare(pair: any, drag: number): number
				local bow, ammo = pair.bow, pair.ammo
				local ammoSpeed = ammo.ammoSpeed or 0
				local full = bow.weaponProjectileSpeed * (if ammoSpeed > 0 then ammoSpeed else 1)
				local ammoRange = ammo.ammoRange or 0
				local maxRange = if ammoRange > 0 then ammoRange else bow.weaponMaxRange
				local worst = 0
				for _, drawScale in ipairs({ 0.3, 0.65, 1 }) do
					for _, step in ipairs({ 1, 4 }) do
						for pitch = -90, 90, 10 do
							local rays = 0
							B.simulate(
								function()
									rays += 1
									return nil
								end,
								s.Vector3.new(0, 0, 0),
								direction(s, pitch),
								full * drawScale,
								80 * ammo.ammoDrop,
								maxRange,
								step,
								drag
							)
							worst = math.max(worst, rays / B.stepCap(maxRange, step))
						end
					end
				end
				return worst
			end
			for _, pair in ipairs(realPairs(s)) do
				local label = pair.bow.id .. " with " .. pair.ammo.id
				local share = worstShare(pair, pair.ammo.ammoDrag or 0)
				expect(share > 0 and share < 0.25, `{label} uses {share} of the cap`)
				local limit = worstShare(pair, A.AMMO_MAX_DRAG)
				expect(limit < 0.25, `{label} at the drag limit uses {limit} of the cap`)
			end
		end,
	},
	{
		name = "Ballistics: input that is not finite is a miss at the origin without a raycast",
		run = function(s)
			local V3 = s.Vector3
			local origin = V3.new(3, 4, 5)
			local flat = V3.new(1, 0, 0)
			local good: { any } = { flat, 180, 80, 300, 4, 0.001 }
			local names = { "dir", "speed", "gravity", "maxRange", "step", "dragK" }
			local bad: { any } = { 0 / 0, math.huge, -math.huge }
			for index, name in ipairs(names) do
				for _, value in ipairs(bad) do
					local args = table.clone(good)
					args[index] = if name == "dir" then V3.new(value, 0, 1) else value
					expectMissAtOrigin(s, `{name} = {value}`, origin, args)
				end
			end
			for _, value in ipairs(bad) do
				-- NaN never equals itself, so the origin is compared by identity.
				local broken = V3.new(0, value, 0)
				local rays = 0
				local result, position, path = s.ballistics.simulate(function()
					rays += 1
					return nil
				end, broken, flat, 180, 80, 300, 4)
				expect(result == nil and rays == 0 and #path == 2, `origin {value}: a miss without a raycast`)
				expect(position.X == 0 and position.Z == 0, `origin {value}: at the origin`)
			end
			expectMissAtOrigin(s, "zero direction", origin, { V3.new(0, 0, 0), 180, 80, 300, 4, 0 })
			expectMissAtOrigin(s, "step 0", origin, { flat, 180, 80, 300, 0, 0 })
			expectMissAtOrigin(s, "negative step", origin, { flat, 180, 80, 300, -4, 0 })
			expectMissAtOrigin(s, "speed beyond a Vector3 component", origin, { flat, 1e300, 80, 300, 4, 0 })
			expectMissAtOrigin(
				s,
				"gravity beyond a Vector3 component",
				origin,
				{ flat, 180, 1e300, 300, 4, 0 }
			)
			-- Positive control: the same call with good values flies.
			local world = newWorld()
			s.ballistics.simulate(world.raycast, origin, flat, 180, 80, 300, 4, 0.001)
			expect(#world.rays > 50, "good values fly")
		end,
	},
	{
		name = "Ballistics in Combat: ammoDrag of the ammo reaches the shot, and the path is the simulated one",
		run = function(s)
			local V3 = s.Vector3
			local target = V3.new(0, 40, -200)
			-- Fires one full-draw shot; returns the reported path and the first ray's origin.
			local function shoot(ammoDrag: any, compensated: boolean): ({ any }, any, any)
				local rec = s.newCombat({
					TestBow = {
						id = "TestBow",
						weaponKind = "bow",
						weaponDrawTime = 0.2,
						weaponProjectileSpeed = 180,
						weaponMaxRange = 300,
						weaponAmmo = "TestAmmo",
					},
					TestAmmo = { id = "TestAmmo", ammoDrag = ammoDrag },
				})
				rec.bowConfig.AimCompensation = compensated
				local origin: any = nil
				rec.onRaycast = function(from: any): any
					origin = origin or from
					return nil
				end
				rec.module.start({ bow = true })
				local archer = s.newArcher()
				archer.hold("TestBow")
				rec.handlers.BowDraw[1](archer.player)
				rec.now += 1
				rec.handlers.BowRelease[1](archer.player, target, 1)
				local payload = rec.fired[#rec.fired].payload
				expect(payload.ok and payload.source == "bow" and payload.hit == false, "an accepted miss")
				return payload.path, origin, rec
			end
			for _, compensated in ipairs({ false, true }) do
				for _, drag in ipairs({ 0, 0.002, 0.01 }) do
					local label = `compensation {compensated}, drag {drag}`
					local path, origin, rec = shoot(drag, compensated)
					local world = newWorld()
					-- The compensation (B2) solves without drag, whatever the ammo has.
					local dir = if compensated
						then (s.ballistics.solveLaunch(origin, target, 180, 80))
						else (target - origin).Unit
					local _, _, wanted =
						s.ballistics.simulate(world.raycast, origin, dir, 180, 80, 300, 4, drag)
					expect(rec.raycasts == #world.rays, label .. ": one Workspace raycast per step")
					expect(#path == #wanted, label .. ": waypoint count")
					for index, point in ipairs(wanted) do
						expect(same(path[index], point), `{label}: waypoint {index}`)
					end
				end
				local none, zero = shoot(nil, compensated), shoot(0, compensated)
				local some = shoot(0.01, compensated)
				expect(same(none[#none], zero[#zero]), "absent means no drag")
				expect(not same(none[#none], some[#some]), "drag changes the flight")
			end
		end,
	},
	{
		name = "Ballistics in Combat: a hit damages the mob behind the part; a wall only ends the path",
		run = function(s)
			local V3 = s.Vector3
			local impact = V3.new(0, 3, -12)
			local function shootAt(part: any, model: any): any
				local rec = s.newCombat({
					TestBow = { id = "TestBow", weaponKind = "bow", weaponDrawTime = 0.2, weaponDamage = 10 },
				})
				rec.mobs = { model }
				rec.onRaycast = function(): any
					return if rec.raycasts == 3 then { Position = impact, Instance = part } else nil
				end
				rec.module.start({ bow = true })
				local archer = s.newArcher()
				archer.hold("TestBow")
				rec.handlers.BowDraw[1](archer.player)
				rec.now += 1
				rec.handlers.BowRelease[1](archer.player, V3.new(0, 3, -30), 1)
				expect(rec.raycasts == 3, "the flight ends at the hit")
				local path = rec.fired[#rec.fired].payload.path
				expect(same(path[#path], impact), "the path ends at the hit")
				return rec
			end
			local humanoid = { Health = 100 }
			local mob = {
				Name = "Mob",
				FindFirstChildOfClass = function(_, class: string): any
					return if class == "Humanoid" then humanoid else nil
				end,
				GetAttribute = function(): any
					return nil
				end,
			}
			local limb = {
				FindFirstAncestorWhichIsA = function(_, class: string): any
					return if class == "Model" then mob else nil
				end,
			}
			local rec = shootAt(limb, mob)
			expect(#rec.damaged == 1 and rec.damaged[1].model == mob, "the mob is damaged once")
			expect(rec.damaged[1].damage == 10, "full draw, full damage")
			local wall = {
				FindFirstAncestorWhichIsA = function(): any
					return nil
				end,
			}
			expect(#shootAt(wall, mob).damaged == 0, "a wall takes no damage")
		end,
	},
	{
		name = "Ballistics data: ammoDrag is optional, 0 to 0.01, and passes through; anything else rejects the ammo",
		run = function(s)
			local A = s.adapter
			local function map(ammoDrag: any): (any, { any })
				local items = {
					Dart = { Name = "Dart", Type = "Ammo", ammoDamage = 1, ammoDrop = 1, ammoDrag = ammoDrag },
				}
				local defs, rejected = A.toItemDefs(items)
				return defs[1], rejected
			end
			for _, good in ipairs({ 0, 0.001, A.AMMO_MAX_DRAG }) do
				local def, rejected = map(good)
				expect(#rejected == 0 and def.ammoDrag == good, `ammoDrag {good} passes through`)
			end
			local def, rejected = map(nil)
			expect(#rejected == 0 and def.ammoDrag == nil, "absent stays absent")
			local bad: { any } =
				{ -1e-6, -math.huge, 0 / 0, math.huge, A.AMMO_MAX_DRAG * 1.001, 1, "0.001", true, {} }
			for _, value in ipairs(bad) do
				local none, reasons = map(value)
				expect(none == nil, `ammoDrag {tostring(value)} registers nothing`)
				expect(
					#reasons == 1 and reasons[1].reason == "invalid-ammo-drag",
					`ammoDrag {tostring(value)} reason`
				)
			end
		end,
	},
	{
		name = "Ballistics data: every real ammo item still flies without drag (values wait for a playtest)",
		run = function(s)
			local seen = 0
			for id, item in pairs(s.items) do
				if item.Type == "Ammo" then
					seen += 1
					expect(item.ammoDrag == 0, id .. ".ammoDrag")
				end
			end
			expect(seen >= 4, "the ammo items are found")
		end,
	},
	{
		name = "Ballistics source: Combat delegates; the module has no require, service or Instance",
		run = function(s)
			local function count(source: string, needle: string): number
				local n, at = 0, 1
				while true do
					local from, to = string.find(source, needle, at, true)
					if from == nil or to == nil then
						return n
					end
					n += 1
					at = to + 1
				end
			end
			local combat = s.read(COMBAT)
			expect(count(combat, "require(script.Parent.Ballistics)") == 1, "Combat requires Ballistics")
			expect(count(combat, "Ballistics.simulate(") == 1, "one simulation call")
			expect(count(combat, "0.5 * g") == 0, "no second arc loop in Combat")
			local module = s.read(MODULE)
			for _, needle in ipairs({
				"require(",
				"game:",
				"game.",
				"script.",
				"Workspace",
				"workspace",
				"Instance.",
			}) do
				expect(count(module, needle) == 0, "Ballistics must not contain " .. needle)
			end
			expect(count(module, "Eldoria") == 0, "Ballistics knows nothing of Eldoria")
		end,
	},
}

return cases
