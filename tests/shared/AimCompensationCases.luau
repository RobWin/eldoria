--!strict
-- B2: the server raises the launch so that the arc passes through the aim point: Ballistics.solveLaunch (pure) and its
-- use by the REAL vendor Combat.luau behind Bow.AimCompensation. Lune only: fake raycasts, no Studio run.
-- Subject: { ballistics, defaults = CombatConfig.DEFAULTS, aim = BowAim, newCombat, newArcher, Vector3 = Lune Vector3,
-- items = ItemData.Items, read = readFile }.
type Case = { name: string, run: (any) -> () }

local COMBAT = "src/shared/SurvivorCore/systems/Combat.luau"
local GRAVITY = 80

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

local function same(a: any, b: any): boolean
	return a.X == b.X and a.Y == b.Y and a.Z == b.Z
end

-- Degrees above the horizon.
local function pitchOf(v: any): number
	return math.deg(math.atan2(v.Y, math.sqrt(v.X * v.X + v.Z * v.Z)))
end

-- Deterministic pseudo random numbers (LCG), so a failure can be repeated.
local function newRandom(seed: number): (number, number) -> number
	local state = seed
	return function(low: number, high: number): number
		state = (state * 1103515245 + 12345) % 2147483648
		return low + (high - low) * (state / 2147483648)
	end
end

local function distanceToSegment(point: any, from: any, segment: any): number
	local t = math.clamp((point - from):Dot(segment) / segment:Dot(segment), 0, 1)
	return (point - (from + segment * t)).Magnitude
end

-- Flies the shot through empty air and returns how close it comes to `target`.
local function missDistance(
	s: any,
	origin: any,
	target: any,
	dir: any,
	speed: number,
	gravity: number,
	maxRange: number,
	step: number
): number
	local best = math.huge
	s.ballistics.simulate(function(from: any, segment: any): any
		best = math.min(best, distanceToSegment(target, from, segment))
		return nil
	end, origin, dir, speed, gravity, maxRange, step)
	return best
end

-- The simulation flies chords of the parabola; between two points they are at most this far below it.
local function chordError(speed: number, gravity: number, step: number): number
	return gravity * (step / math.max(1, speed)) ^ 2 / 8
end

local function expectBound(origin: any, target: any, dir: any, label: string)
	local direct = pitchOf(target - origin)
	local solved = pitchOf(dir)
	expect(solved >= direct - 1e-3, `{label}: pitch {solved} is not below the direct pitch {direct}`)
	expect(solved <= 45 + direct / 2 + 1e-3, `{label}: pitch {solved} is at most 45 + {direct} / 2`)
end

local PLAIN = {
	FindFirstAncestorWhichIsA = function(): any
		return nil
	end,
}

-- Fires one shot through the real Combat. options: bow = def fields, ammo = def fields, config = Bow config overrides
-- (the value "absent" removes a bow or config field), hold = seconds drawn of a draw time of 1, raycast = (from, segment) -> any.
local function shoot(s: any, target: any, options: any): any
	local bow = {
		id = "TestBow",
		weaponKind = "bow",
		weaponDrawTime = 1,
		weaponProjectileSpeed = 180,
		weaponMaxRange = 300,
		weaponAmmo = "TestAmmo",
	}
	local ammo = { id = "TestAmmo" }
	for key, value in pairs(options.bow or {}) do
		(bow :: any)[key] = if value == "absent" then nil else value
	end
	for key, value in pairs(options.ammo or {}) do
		(ammo :: any)[key] = value
	end
	local rec = s.newCombat({ TestBow = bow, TestAmmo = ammo })
	for key, value in pairs(options.config or {}) do
		rec.bowConfig[key] = if value == "absent" then nil else value
	end
	local rays: { any } = {}
	rec.onRaycast = function(from: any, segment: any): any
		table.insert(rays, { from = from, segment = segment })
		return if options.raycast then options.raycast(from, segment) else nil
	end
	rec.module.start({ bow = true })
	local archer = s.newArcher()
	archer.hold("TestBow")
	rec.handlers.BowDraw[1](archer.player)
	rec.now += options.hold or 1
	rec.handlers.BowRelease[1](archer.player, target, 1)
	local payload = rec.fired[#rec.fired].payload
	return { rec = rec, rays = rays, payload = payload, path = payload.path, archer = archer }
end

-- Launch direction and speed of a shot, from its first ray (undoes the first step of gravity).
local function launchOf(s: any, shot: any, speed: number, gravity: number): any
	local dt = 4 / speed
	return (shot.rays[1].segment + s.Vector3.new(0, 0.5 * gravity * dt * dt, 0)) / dt
end

local function expectSameFlight(a: any, b: any, label: string)
	expect(#a.rays == #b.rays, label .. ": raycast count")
	for index, ray in ipairs(a.rays) do
		local other = b.rays[index]
		expect(same(ray.from, other.from) and same(ray.segment, other.segment), `{label}: ray {index}`)
	end
	expect(#a.path == #b.path, label .. ": waypoint count")
	for index, point in ipairs(a.path) do
		expect(same(point, b.path[index]), `{label}: waypoint {index}`)
	end
end

-- The same shot with the compensation on and off.
local function shootBoth(s: any, target: any, options: any): (any, any)
	local function with(compensated: boolean): any
		local copy = table.clone(options)
		copy.config = table.clone(options.config or {})
		copy.config.AimCompensation = compensated
		return shoot(s, target, copy)
	end
	return with(true), with(false)
end

local ROOT_HEIGHT = 3 -- newArcher stands at (0, 3, 0); the arrow starts 1.5 studs above that

-- Unit vector at `degrees` above the horizon, towards -Z.
local function heading(s: any, degrees: number): any
	return s.Vector3.new(0, math.sin(math.rad(degrees)), -math.cos(math.rad(degrees)))
end

-- What the real client maths (BowAim) sends with nothing under the crosshair: camera 12 studs behind the archer, `offset`
-- beside that line.
local function noHitPoint(s: any, direction: any, offset: any, range: any): any
	local root = s.Vector3.new(0, ROOT_HEIGHT, 0)
	local start, span = s.aim.cast(root - direction * 12 + offset, direction, root, range)
	return s.aim.point(start, span, nil)
end

-- Flat ground at height 0.
local function ground(from: any, segment: any): any
	if from.Y + segment.Y >= 0 then
		return nil
	end
	return { Position = from + segment * (from.Y / -segment.Y), Instance = PLAIN }
end

-- Highest point, height at 20 and 50 studs and the end of a shot towards -Z over the flat ground.
local function measure(s: any, shot: any, hold: number): any
	local apex = 0
	for _, ray in ipairs(shot.rays) do
		apex = math.max(apex, ray.from.Y)
	end
	local function heightAt(distance: number): number
		for _, ray in ipairs(shot.rays) do
			local from, to = -ray.from.Z, -(ray.from.Z + ray.segment.Z)
			if from <= distance and distance < to then
				return ray.from.Y + ray.segment.Y * (distance - from) / (to - from)
			end
		end
		return 0
	end
	return {
		pitch = pitchOf(launchOf(s, shot, 180 * (0.3 + 0.7 * hold), GRAVITY)),
		apex = apex,
		at20 = heightAt(20),
		at50 = heightAt(50),
		ending = -shot.path[#shot.path].Z,
	}
end

-- Shortbow aimed at the ground 200 studs away: draw (0 = tap), launch pitch, highest point, height at 20 and 50 studs, and
-- the distance where the flight ends. Documented in docs/RANGED-ANIMATION.md, section 11.
local FAR_GROUND = {
	{ hold = 0, pitch = 44.4, apex = 13.4, at20 = 13.3, at50 = 0, ending = 41 },
	{ hold = 0.25, pitch = 44.4, apex = 26.8, at20 = 19.8, at50 = 26.6, ending = 96 },
	{ hold = 0.5, pitch = 44.4, apex = 46.3, at20 = 21.8, at50 = 39.1, ending = 176 },
	{ hold = 0.75, pitch = 21.7, apex = 23.3, at20 = 11.6, at50 = 19.1, ending = 200 },
	{ hold = 1, pitch = 13.4, apex = 15.4, at20 = 8.7, at50 = 13.2, ending = 200 },
}

local cases: { Case } = {
	{
		name = "Aim compensation: the simulated arc passes through the target (900 random shots, up, down, near, far)",
		run = function(s)
			local random = newRandom(20261224)
			local exact, short, up, down, close, far = 0, 0, 0, 0, 0, 0
			for i = 1, 900 do
				local speed = random(54, 400)
				local gravity = if i % 9 == 0 then 0 else GRAVITY * random(0.1, 2)
				local step = if i % 2 == 0 then 1 else 4
				local origin = s.Vector3.new(random(-200, 200), random(0, 60), random(-200, 200))
				local yaw = math.rad(random(0, 360))
				local dx = if i % 3 == 0 then random(0.5, 15) else random(15, 300)
				local dy = random(-100, 100)
				local target = origin + s.Vector3.new(dx * math.cos(yaw), dy, dx * math.sin(yaw))
				local dir, status = s.ballistics.solveLaunch(origin, target, speed, gravity)
				local label = `shot {i} (dx {dx}, dy {dy}, speed {speed}, gravity {gravity})`
				near(dir.Magnitude, 1, 1e-5, label .. ": unit direction")
				expectBound(origin, target, dir, label)
				-- Same heading as the direct line.
				near(dir.X * math.sin(yaw) - dir.Z * math.cos(yaw), 0, 1e-4, label .. ": heading")
				expect(dir.X * math.cos(yaw) + dir.Z * math.sin(yaw) >= 0, label .. ": forwards")
				-- Range 1200: no low arc in this set is longer, so maxRange plays no part.
				local miss = missDistance(s, origin, target, dir, speed, gravity, 1200, step)
				if status == "exact" then
					near(
						miss,
						0,
						chordError(speed, gravity, step) + 0.02,
						label .. ": distance to the target"
					)
					exact += 1
					up += if dy > 0 then 1 else 0
					down += if dy < 0 then 1 else 0
					close += if dx < 15 then 1 else 0
					far += if dx > 200 then 1 else 0
				else
					expect(status == "out_of_range", label .. ": status " .. tostring(status))
					-- The highest point any arc reaches at this distance is still below the target.
					local ceiling = speed ^ 2 / (2 * gravity) - gravity * dx * dx / (2 * speed ^ 2)
					expect(dy > ceiling - 0.01, label .. ": really unreachable")
					near(pitchOf(dir), 45 + pitchOf(target - origin) / 2, 1e-3, label .. ": pitch")
					short += 1
				end
			end
			expect(exact > 500 and short > 80, `exact {exact} and unreachable {short} are both covered`)
			expect(up > 150 and down > 150 and close > 100 and far > 60, "up, down, near and far are covered")
		end,
	},
	{
		name = "Aim compensation: straight up and down, gravity 0 and the speed floor",
		run = function(s)
			local V3, solve = s.Vector3, s.ballistics.solveLaunch
			local origin = V3.new(5, 10, -5)
			for _, dy in ipairs({ -60, -5, 5, 60, 200 }) do
				local target = origin + V3.new(0, dy, 0)
				local dir, status = solve(origin, target, 180, GRAVITY)
				expect(status == "exact", `vertical {dy}: exact`)
				near(dir.Y, math.sign(dy), 1e-6, `vertical {dy}: direction`)
				near(missDistance(s, origin, target, dir, 180, GRAVITY, 500, 1), 0, 0.02, `vertical {dy}`)
			end
			-- Above the apex of a vertical shot (180^2 / 160 = 202.5).
			local dir, status = solve(origin, origin + V3.new(0, 210, 0), 180, GRAVITY)
			expect(status == "out_of_range", "above the apex")
			near(dir.Y, 1, 1e-6, "still straight up")

			for _, offset in ipairs({
				V3.new(30, 0, 40),
				V3.new(-10, 25, 3),
				V3.new(200, -80, 0),
				V3.new(0, 9, 0),
			}) do
				local flat, flatStatus = solve(origin, origin + offset, 100, 0)
				expect(flatStatus == "exact", "gravity 0 reaches everything")
				near((flat - offset.Unit).Magnitude, 0, 1e-5, "gravity 0 is the direct direction")
			end

			-- simulate floors the speed at 1, so the solution has to use 1 as well.
			local near1 = origin + V3.new(0.005, 0, 0)
			local slow, slowStatus = solve(origin, near1, 0.2, GRAVITY)
			local one = solve(origin, near1, 1, GRAVITY)
			expect(slowStatus == "exact" and same(slow, one), "speed below 1 is solved as 1")
		end,
	},
	{
		name = "Aim compensation: out of range launches at 45 degrees + half the direct pitch and falls short",
		run = function(s)
			local V3 = s.Vector3
			local origin = V3.new(0, 0, 0)
			for _, offset in ipairs({ V3.new(300, 0, 0), V3.new(0, 100, -200), V3.new(-300, -60, 0) }) do
				local dir, status = s.ballistics.solveLaunch(origin, offset, 100, GRAVITY)
				expect(status == "out_of_range", "unreachable at speed 100")
				near(pitchOf(dir), 45 + pitchOf(offset) / 2, 1e-3, "launch pitch")
				-- Where the arc crosses the line to the target: short of it, and no other pitch gets farther.
				local function reach(pitch: number): number
					local alpha, theta = math.rad(pitchOf(offset)), math.rad(pitch)
					local along = 2 * 100 ^ 2 * math.cos(theta) * math.sin(theta - alpha)
					return along / (GRAVITY * math.cos(alpha) ^ 2)
				end
				local best = reach(pitchOf(dir))
				expect(best < offset.Magnitude, "falls short")
				expect(best > reach(pitchOf(dir) + 1) and best > reach(pitchOf(dir) - 1), "the farthest arc")
				local crossing = offset.Unit * best
				local miss = missDistance(s, origin, crossing, dir, 100, GRAVITY, 1200, 1)
				near(miss, 0, 0.05, "the simulation agrees with the crossing")
			end
		end,
	},
	{
		name = "Aim compensation: the edge of the reach is seamless",
		run = function(s)
			local origin = s.Vector3.new(0, 0, 0)
			local speed = 128 -- 128^2 / 80 = 204.8 studs of flat reach
			for _, dx in ipairs({ 40, 100, 204.8, 300 }) do
				local edge = speed ^ 2 / (2 * GRAVITY) - GRAVITY * dx * dx / (2 * speed ^ 2)
				local inside = s.Vector3.new(dx, edge - 0.01, 0)
				local outside = s.Vector3.new(dx, edge + 0.01, 0)
				local a, statusA = s.ballistics.solveLaunch(origin, inside, speed, GRAVITY)
				local b, statusB = s.ballistics.solveLaunch(origin, outside, speed, GRAVITY)
				expect(statusA == "exact" and statusB == "out_of_range", `dx {dx}: both sides of the edge`)
				near(pitchOf(a), pitchOf(b), 1.5, `dx {dx}: no jump in the pitch`)
				near(missDistance(s, origin, inside, a, speed, GRAVITY, 1200, 1), 0, 0.02, `dx {dx}: inside`)
				near(
					missDistance(s, origin, outside, b, speed, GRAVITY, 1200, 1),
					0,
					0.05,
					`dx {dx}: outside`
				)
			end
			-- Exactly on it (all numbers are exact in a float): discriminant 0 is still "exact", at 45 degrees.
			local onEdge, status = s.ballistics.solveLaunch(origin, s.Vector3.new(128, 0, 0), 128, 128)
			expect(status == "exact", "discriminant 0")
			near(pitchOf(onEdge), 45, 1e-4, "45 degrees on the flat edge")
		end,
	},
	{
		name = "Aim compensation: maxRange is arc length; at 290 studs full draw still arrives, 80 % draw ends before it",
		run = function(s)
			local origin, target = s.Vector3.new(0, 0, 0), s.Vector3.new(290, 0, 0)
			for _, row in ipairs({
				{ speed = 180, pitch = 22.9, miss = 0 },
				{ speed = 180 * 0.86, pitch = 37.7, miss = 14.5 },
			}) do
				local dir, status = s.ballistics.solveLaunch(origin, target, row.speed, GRAVITY)
				expect(status == "exact", "reachable by the arc")
				near(pitchOf(dir), row.pitch, 0.1, "launch pitch")
				local miss = missDistance(s, origin, target, dir, row.speed, GRAVITY, 300, 4)
				near(miss, row.miss, 0.1, `speed {row.speed}: distance to the target`)
			end
		end,
	},
	{
		name = "Aim compensation: unusable numbers give the direct direction as degenerate, never an error",
		run = function(s)
			local V3, solve = s.Vector3, s.ballistics.solveLaunch
			local origin, target = V3.new(1, 2, 3), V3.new(40, 9, -20)
			local direct = (target - origin).Unit
			for _, bad in ipairs({ 0 / 0, math.huge, -math.huge }) do
				for _, args in ipairs({ { bad, GRAVITY }, { 180, bad }, { bad, bad } }) do
					local dir, status = solve(origin, target, args[1], args[2])
					expect(status == "degenerate" and same(dir, direct), `speed {args[1]}, gravity {args[2]}`)
				end
				local _, badTarget = solve(origin, V3.new(1, bad, 1), 180, GRAVITY)
				local _, badOrigin = solve(V3.new(bad, 0, 0), target, 180, GRAVITY)
				expect(badTarget == "degenerate" and badOrigin == "degenerate", `points with {bad}`)
			end
			-- Finite input whose intermediate numbers overflow.
			for _, args in ipairs({ { 1e100, 0 }, { 1e100, GRAVITY }, { 180, 1e200 }, { 1e160, 0 } }) do
				local dir, status = solve(origin, target, args[1], args[2])
				expect(status == "degenerate" and same(dir, direct), `overflow {args[1]}, {args[2]}`)
			end
			local dir, status = solve(origin, target, 180, -GRAVITY)
			expect(status == "degenerate" and same(dir, direct), "negative gravity")
			local _, zero = solve(origin, origin, 180, GRAVITY)
			expect(zero == "degenerate", "target at the origin")
		end,
	},
	{
		name = "Aim compensation in Combat: the arrow lands on the aim point; without it gravity pulls it below",
		run = function(s)
			local V3 = s.Vector3
			local origin = V3.new(0, 4.5, 0)
			local shots = 0
			for _, target in ipairs({
				V3.new(0, 3, -30),
				V3.new(0, 2, -100),
				V3.new(0, 25, -80),
				V3.new(60, -20, -60),
			}) do
				for _, setup in ipairs({
					{ hold = 1 },
					{ hold = 0.6 },
					{ hold = 1, ammo = { ammoDrop = 1.5 } },
					{ hold = 0.8, ammo = { ammoDrop = 2, ammoSpeed = 1.25 } },
				}) do
					-- A wall through the target, across the line of fire.
					local normal = V3.new(target.X, 0, target.Z).Unit
					local wall = normal:Dot(target)
					local function raycast(from: any, segment: any): any
						local before, after = normal:Dot(from), normal:Dot(from + segment)
						if after < wall then
							return nil
						end
						return {
							Position = from + segment * ((wall - before) / (after - before)),
							Instance = PLAIN,
						}
					end
					local label =
						`target {target}, draw {setup.hold}, drop {setup.ammo and setup.ammo.ammoDrop}`
					local function impact(compensated: boolean): any
						local shot = shoot(s, target, {
							hold = setup.hold,
							ammo = setup.ammo,
							config = { AimCompensation = compensated },
							raycast = raycast,
						})
						expect(shot.payload.ok, label .. ": accepted")
						expect(same(shot.rays[1].from, origin), label .. ": starts at the same origin")
						return shot.path[#shot.path]
					end
					local on, off = impact(true), impact(false)
					near((on - target).Magnitude, 0, 0.1, label .. ": distance from the crosshair")
					expect(off.Y < target.Y - 1, `{label}: the direct shot lands at height {off.Y}`)
					shots += 1
				end
			end
			expect(shots == 16, "every combination ran")
		end,
	},
	{
		name = "Aim compensation in Combat: only the boolean true switches it on; off is the direct shot exactly",
		run = function(s)
			local target = s.Vector3.new(20, 12, -90)
			local origin = s.Vector3.new(0, 4.5, 0)
			-- The B1 path: straight at the point.
			local direct = { rays = {} :: { any }, path = nil :: any }
			local _, _, path = s.ballistics.simulate(function(from: any, segment: any): any
				table.insert(direct.rays, { from = from, segment = segment })
				return nil
			end, origin, (target - origin).Unit, 180, GRAVITY, 300, 4, 0)
			direct.path = path
			local offValues: { any } = { false, "absent", "true", 1, 0, {} }
			for _, value in ipairs(offValues) do
				local shot = shoot(s, target, { config = { AimCompensation = value } })
				expectSameFlight(shot, direct, `AimCompensation = {tostring(value)}`)
			end
			local on = shoot(s, target, { config = { AimCompensation = true } })
			expect(not same(on.rays[1].segment, direct.rays[1].segment), "true changes the launch")
			expect(#on.rec.removed == 1, "one arrow either way")
		end,
	},
	{
		name = "Aim compensation in Combat: a degenerate solve still fires the direct shot and spends one arrow once",
		run = function(s)
			local target = s.Vector3.new(0, 10, -60)
			local function fire(config: any, point: any): any
				local shot = shoot(s, point, { config = config })
				expect(shot.payload.ok == true and shot.payload.source == "bow", "accepted")
				expect(#shot.rec.removed == 1 and shot.rec.removed[1].qty == 1, "one arrow spent")
				-- The draw is over: a replayed release costs nothing.
				shot.rec.now += 1
				shot.rec.handlers.BowRelease[1](shot.archer.player, point, 1)
				expect(#shot.rec.removed == 1, "a replay spends nothing")
				return shot
			end
			local on = fire({ Gravity = -GRAVITY, AimCompensation = true }, target)
			local off = fire({ Gravity = -GRAVITY, AimCompensation = false }, target)
			expect(#on.rays > 50, "the shot flies")
			expectSameFlight(on, off, "negative gravity")
			-- To the last bit: many points, because one more normalisation changes only some of them.
			local random = newRandom(20261225)
			for i = 1, 40 do
				local point = s.Vector3.new(random(-90, 90), random(-20, 60), random(-90, -5))
				expectSameFlight(
					shoot(s, point, { config = { Gravity = -GRAVITY, AimCompensation = true } }),
					shoot(s, point, { config = { Gravity = -GRAVITY, AimCompensation = false } }),
					`negative gravity, point {i}`
				)
			end
			-- Numbers the simulation refuses as well: a miss at the origin, no error.
			for _, gravity in ipairs({ 0 / 0, math.huge }) do
				local shot = fire({ Gravity = gravity, AimCompensation = true }, target)
				expect(#shot.rays == 0 and #shot.path == 2, `gravity {gravity}: a miss at the origin`)
			end
			-- An aim point at the origin of the arrow has no direction: the look direction, as before.
			local inside = s.Vector3.new(0, 4.505, 0)
			local a = fire({ AimCompensation = true }, inside)
			local b = fire({ AimCompensation = false }, inside)
			expectSameFlight(a, b, "aim point at the origin")
			expect(a.rays[1].segment.Z < -3.9, "looks along -Z")
		end,
	},
	{
		name = "Aim compensation in Combat: with nothing under the crosshair the shot stays level, exactly as without it",
		run = function(s)
			local V3 = s.Vector3
			local origin = V3.new(0, ROOT_HEIGHT + 1.5, 0)
			local shoulder = V3.new(2, 3, 0)
			for _, hold in ipairs({ 0, 0.25, 0.5, 0.75, 1 }) do
				local point = noHitPoint(s, heading(s, 0), shoulder, 300)
				near(-point.Z, 300, 1e-3, "the client sends the end of the range")
				local on, off = shootBoth(s, point, { hold = hold, raycast = ground })
				expectSameFlight(on, off, `level, draw {hold}`)
				local flight = measure(s, on, hold)
				near(flight.pitch, 0.3, 0.05, `draw {hold}: level`)
				expect(flight.apex < 4.6, `draw {hold}: highest point {flight.apex}`)
				expect(flight.ending > 17 and flight.ending < 63, `draw {hold}: ends at {flight.ending}`)
			end
			-- The nearest and the farthest point the client can send: camera straight up and straight down.
			for _, extreme in ipairs({ { 1, 298.5 }, { -1, 301.5 } }) do
				local vertical = noHitPoint(s, V3.new(0, extreme[1], 0), V3.new(0, 0, 0), 300)
				near((vertical - origin).Magnitude, extreme[2], 1e-3, "distance of the extreme")
				-- A vertical shot is the same either way, so the flight is compared one degree beside it.
				for _, hold in ipairs({ 0.5, 1 }) do
					local label = `{extreme[2]} studs, draw {hold}`
					local point = noHitPoint(s, heading(s, 89 * extreme[1]), V3.new(0, 0, 0), 300)
					near((point - origin).Magnitude, extreme[2], 1e-3, label)
					local on, off = shootBoth(s, point, { hold = hold })
					expectSameFlight(on, off, label)
				end
			end
			-- Every ranged item, with the range its client uses.
			local checked = 0
			for id, item in pairs(s.items) do
				if item.weaponMaxRange ~= nil then
					for _, degrees in ipairs({ -89, -30, 0, 30, 89 }) do
						local point = noHitPoint(s, heading(s, degrees), shoulder, item.weaponMaxRange)
						local on, off =
							shootBoth(s, point, { bow = { weaponMaxRange = item.weaponMaxRange } })
						expectSameFlight(on, off, `{id} at {degrees} degrees`)
					end
					checked += 1
				end
			end
			expect(checked >= 2, "the items have ranged weapons")
		end,
	},
	{
		name = "Aim compensation in Combat: 290 studs is compensated, 292 is direct, measured from the arrow's origin",
		run = function(s)
			local origin = s.Vector3.new(0, ROOT_HEIGHT + 1.5, 0)
			local root = s.Vector3.new(0, ROOT_HEIGHT, 0)
			for _, hold in ipairs({ 0.5, 1 }) do
				for _, degrees in ipairs({ -60, 0, 60 }) do
					local label = `{degrees} degrees, draw {hold}`
					local on, off = shootBoth(s, origin + heading(s, degrees) * 290, { hold = hold })
					expect(not same(on.rays[1].segment, off.rays[1].segment), label .. ": 290 is raised")
					on, off = shootBoth(s, origin + heading(s, degrees) * 292, { hold = hold })
					expectSameFlight(on, off, label .. ": 292")
				end
			end
			-- Measured from the root, these two would be on the other side of 291.
			expect((origin + heading(s, 60) * 290 - root).Magnitude > 291.2, "290 upwards")
			expect((origin + heading(s, -60) * 292 - root).Magnitude < 290.8, "292 downwards")
			-- The jump, level at full draw (known behaviour).
			local function pitchAt(distance: number): number
				local shot = shoot(s, origin + heading(s, 0) * distance, {})
				return pitchOf(launchOf(s, shot, 180, GRAVITY))
			end
			near(pitchAt(290), 22.9, 0.1, "launch pitch at 290 studs")
			near(pitchAt(292), 0, 0.01, "launch pitch at 292 studs")
		end,
	},
	{
		name = "Aim compensation in Combat: the limit follows the bow's range, then the Config, never the ammo's range",
		run = function(s)
			local origin = s.Vector3.new(0, ROOT_HEIGHT + 1.5, 0)
			local rows: { any } = {
				{ options = { bow = { weaponMaxRange = 100 } }, raised = 96, direct = 98, flown = 100 },
				{
					options = { bow = { weaponMaxRange = 100 }, ammo = { ammoRange = 300 } },
					raised = 96,
					direct = 98,
					flown = 300,
				},
				{ options = { ammo = { ammoRange = 100 } }, raised = 150, direct = 292, flown = 100 },
				{
					options = { bow = { weaponMaxRange = "absent" }, config = { MaxRange = 200 } },
					raised = 192,
					direct = 196,
					flown = 200,
				},
				{
					options = { bow = { weaponMaxRange = "absent" }, config = { MaxRange = "absent" } },
					raised = 290,
					direct = 292,
					flown = 300,
				},
			}
			for _, row in ipairs(rows) do
				local on, off = shootBoth(s, origin + heading(s, 5) * row.raised, row.options)
				expect(not same(on.rays[1].segment, off.rays[1].segment), `{row.raised} studs is raised`)
				on, off = shootBoth(s, origin + heading(s, 5) * row.direct, row.options)
				expectSameFlight(on, off, `{row.direct} studs`)
				-- The flight itself still ends at the ammo's range first, then the same chain.
				local flown = 0
				for _, ray in ipairs(on.rays) do
					flown += ray.segment.Magnitude
				end
				near(flown, row.flown, 15, "length of the flight")
			end
			-- The client has no fallback: without a range it sends nothing.
			expect(noHitPoint(s, heading(s, 0), s.Vector3.new(0, 0, 0), 300) ~= nil, "a point with a range")
			local start = s.aim.cast(origin, heading(s, 0), origin, nil)
			expect(start == nil, "no segment without a range")
		end,
	},
	{
		name = "Aim compensation in Combat: ground 200 studs away still lobs, by draw strength (known behaviour)",
		run = function(s)
			local V3 = s.Vector3
			local root, target = V3.new(0, ROOT_HEIGHT, 0), V3.new(0, 0, -200)
			local camera = V3.new(2, 6, 12)
			local start, span = s.aim.cast(camera, target - camera, root, 300)
			local point = s.aim.point(start, span, target)
			for _, row in ipairs(FAR_GROUND) do
				local label = `draw {row.hold}`
				local shot = shoot(s, point, { hold = row.hold, raycast = ground })
				local flight = measure(s, shot, row.hold)
				near(flight.pitch, row.pitch, 0.1, label .. ": launch pitch")
				near(flight.apex, row.apex, 0.1, label .. ": highest point")
				near(flight.at20, row.at20, 0.1, label .. ": height at 20 studs")
				near(flight.at50, row.at50, 0.1, label .. ": height at 50 studs")
				near(flight.ending, row.ending, 0.6, label .. ": end of the flight")
			end
		end,
	},
	{
		name = "Aim compensation data: no ammo has drag while the compensation is on",
		run = function(s)
			-- solveLaunch ignores drag. A test and not a runtime check: the shot would only land low.
			local function draggedAmmo(items: any): { string }
				local found = {}
				for id, item in pairs(items) do
					if item.Type == "Ammo" and (item.ammoDrag or 0) > 0 then
						table.insert(found, id)
					end
				end
				return found
			end
			expect(#draggedAmmo({ A = { Type = "Ammo", ammoDrag = 0.001 } }) == 1, "the check finds drag")
			if s.defaults.Bow.AimCompensation == true then
				local found = draggedAmmo(s.items)
				expect(
					#found == 0,
					`{table.concat(found, ", ")}: ammoDrag > 0 while Bow.AimCompensation is on. Ballistics.solveLaunch `
						.. "ignores drag, so the arrow would land below the crosshair. Add drag compensation first "
						.. "(docs/RANGED-ANIMATION.md, section 11)."
				)
			end
		end,
	},
	{
		name = "Aim compensation config: on by default, and the test harness uses the shipped bow values",
		run = function(s)
			expect(s.defaults.Bow.AimCompensation == true, "AimCompensation defaults to true")
			local harness = s.newCombat({}).bowConfig
			for key, value in pairs(s.defaults.Bow) do
				expect(harness[key] == value, `harness Bow.{key} equals the default`)
			end
			for key in pairs(harness) do
				expect(s.defaults.Bow[key] ~= nil, `harness Bow.{key} exists in the defaults`)
			end
		end,
	},
	{
		name = "Aim compensation source: one call in Combat, behind the strict flag and after the ammo spend; none in the client",
		run = function(s)
			local combat = s.read(COMBAT)
			local function at(needle: string): number
				local from, to = string.find(combat, needle, 1, true)
				assert(from ~= nil and to ~= nil, "Combat contains " .. needle)
				expect(string.find(combat, needle, to + 1, true) == nil, "only once: " .. needle)
				return from
			end
			local flag =
				at("cfg.Bow.AimCompensation == true and dir.Magnitude < HORIZON_FRACTION * clientRange then")
			local solve = at("Ballistics.solveLaunch(origin, targetPoint, speed, gravity)")
			expect(at("Inventory.remove(player, ammo, 1)") < flag, "after the ammo spend")
			expect(at("lastShot[player] = now\n") < flag, "after the cooldown starts")
			expect(flag < solve and solve < at("simulateArrow(origin, dir.Unit"), "flag, solve, flight")
			for _, path in ipairs({
				"src/client/EldoriaBow.client.luau",
				"src/shared/Eldoria/BowAim.luau",
				"src/shared/Eldoria/BowIntent.luau",
			}) do
				local source = s.read(path)
				for _, needle in ipairs({ "solveLaunch", "AimCompensation", "Ballistics" }) do
					expect(string.find(source, needle, 1, true) == nil, `{path} must not contain {needle}`)
				end
			end
			-- It runs after the spend, so it must not be able to throw on purpose.
			local module = s.read("src/shared/SurvivorCore/systems/Ballistics.luau")
			for _, needle in ipairs({ "error(", "assert(" }) do
				expect(string.find(module, needle, 1, true) == nil, "Ballistics must not contain " .. needle)
			end
		end,
	},
}

return cases
