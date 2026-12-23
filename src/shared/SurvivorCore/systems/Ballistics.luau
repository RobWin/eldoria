--!strict
--[[
	Ballistics — the arc simulation of a shot, without Instances: the raycast is a function the caller
	passes in, so the Lune tests load this file directly. Require-free. Combat.simulateArrow (server) is the
	caller; it finds the Humanoid behind a hit.

	simulate(raycast, origin, dir, speed, gravity, maxRange, step, dragK?) -> (result?, position, path)
	  raycast(from, segment)  first hit on the segment as a table or RaycastResult with .Position, or nil
	  dir                     any length > 0; speed in studs/s (floored at 1); gravity in studs/s², downwards
	  maxRange                studs along the ARC, not from the origin
	  step                    studs per raycast at launch speed; the time step is fixed at step / speed
	  dragK                   quadratic drag in 1/stud; nil, 0 and negative mean none
	  result                  what raycast returned for the first hit, nil on a miss
	  position                impact point, or where the flight ended
	  path                    waypoints about every 10 studs, always from the origin to `position`

	The rays are contiguous: each starts exactly where the last one ended, so nothing thin is skipped.
	Drag: a = -k * v * |v| makes the speed fall by exp(-k * x) over x studs, whatever the speed. Each step
	applies that factor for its own length, so the drag itself has no step size error. Without drag the loop does
	the same arithmetic in the same order as the loop it replaced in Combat (pinned by BallisticsCases).

	Step cap. Steps needed = (maxRange / step) * r, with r = launch speed / mean speed over the flight.
	  Without drag: r is at most 1 + sqrt(2) = 2.41 (straight up, range ending on the way down).
	  With drag, straight up, r depends only on k * maxRange and b = speed * sqrt(k / gravity). At the largest
	  ammoDrag (0.01) and range (300) the adapter lets through, r is 9.9 for speed 1000 and gravity 80, and
	  its maximum over b is about 12 (b near 17.5).
	STEP_FACTOR = 16 is above that. It is a safety stop, NOT a proven bound over the validator ranges: the
	estimate is continuous and vertical, and Config can change range, gravity and step size. The real bows stay
	far below it (tested). MAX_STEPS is the same cap for range 300 at the smallest step (1) and stops a huge
	maxRange. A flight that runs out of steps is a miss at the last position, with a closed path.

	Input that is not finite, a zero direction and step <= 0 give a miss at the origin, without a raycast.
]]

local Ballistics = {}

Ballistics.STEP_FACTOR = 16
Ballistics.MAX_STEPS = 16 * 300

local WAYPOINT_EVERY = 10 -- studs between recorded waypoints

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and math.abs(n) ~= math.huge
end

local function isFiniteVector(v: Vector3): boolean
	return isFinite(v.X) and isFinite(v.Y) and isFinite(v.Z)
end

-- Raycasts one flight may use.
function Ballistics.stepCap(maxRange: number, step: number): number
	return math.min(Ballistics.STEP_FACTOR * math.ceil(maxRange / step), Ballistics.MAX_STEPS)
end

function Ballistics.simulate(
	raycast: (from: Vector3, segment: Vector3) -> any,
	origin: Vector3,
	dir: Vector3,
	speed: number,
	gravity: number,
	maxRange: number,
	step: number,
	dragK: number?
): (any, Vector3, { Vector3 })
	local path: { Vector3 } = { origin }
	local pos = origin
	local k = if dragK == nil then 0 else dragK

	-- NaN fails `step > 0`, an infinite step gives a step cap of 0; gravity is checked as a vector below.
	local valid = isFiniteVector(origin)
		and isFinite(speed)
		and isFinite(maxRange)
		and step > 0
		and isFinite(k)
	if not valid then
		table.insert(path, pos)
		return nil, pos, path
	end
	local vel = dir.Unit * math.max(1, speed)
	local g = Vector3.new(0, -gravity, 0)
	-- Catches a bad or zero direction (Unit is NaN), a bad gravity and numbers too large for a Vector3 component.
	if not (isFiniteVector(vel) and isFiniteVector(g)) then
		table.insert(path, pos)
		return nil, pos, path
	end

	local dt = step / math.max(1, speed)
	local stepsLeft = Ballistics.stepCap(maxRange, step)
	local lastRecord = 0
	local traveled = 0
	while traveled < maxRange and stepsLeft > 0 do
		stepsLeft -= 1
		local nextPos = pos + vel * dt + 0.5 * g * dt * dt
		vel = vel + g * dt
		local seg = nextPos - pos
		local result = raycast(pos, seg)
		if result then
			table.insert(path, result.Position)
			return result, result.Position, path
		end
		pos = nextPos
		local length = seg.Magnitude
		traveled += length
		if k > 0 then
			vel *= math.exp(-k * length)
		end
		if traveled - lastRecord >= WAYPOINT_EVERY then
			table.insert(path, pos)
			lastRecord = traveled
		end
	end
	table.insert(path, pos)
	return nil, pos, path
end

return Ballistics
