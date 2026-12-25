--!strict
-- Pure maths of a visible shot (no requires, no services): checks what the server sent (remote BowShot), says where
-- the shot is on its path and how fast a shot leaves the bow. Presentation only, the hit was decided on the server before the message was sent. The Vector3
-- values come from the caller; this module only uses their operators.

local ShotPath = {}

ShotPath.MAX_POINTS = 48 -- the cap of the vendor ShotBroadcast
ShotPath.MAX_COORDINATE = 1e6 -- vendor Combat MAX_AIM_MAGNITUDE
ShotPath.FLIGHT_CAP = 1.5 -- seconds; a longer flight is shown faster, so it still ends at the impact

ShotPath.MIN_DRAW_SCALE = 0.3 -- vendor CombatConfig Bow.MinDrawDamageMult, also the share of the speed at no draw

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function isPoint(value: any): boolean
	if typeof(value) ~= "Vector3" then
		return false
	end
	for _, axis in ipairs({ value.X, value.Y, value.Z }) do
		if not isFinite(axis) or math.abs(axis) >= ShotPath.MAX_COORDINATE then
			return false
		end
	end
	return true
end

-- A checked copy { path, speed } of the payload, or nil when any part of it is unusable.
function ShotPath.validate(payload: any): { path: { any }, speed: number }?
	if type(payload) ~= "table" or type(payload.path) ~= "table" then
		return nil
	end
	local speed = payload.speed
	local count = #payload.path
	if not isFinite(speed) or speed <= 0 or count < 2 or count > ShotPath.MAX_POINTS then
		return nil
	end
	local path = table.create(count)
	for index = 1, count do
		local point = payload.path[index]
		if not isPoint(point) then
			return nil
		end
		path[index] = point
	end
	return { path = path, speed = speed }
end

-- Launch speed after `held` seconds of the draw: the formula of the vendor Combat.onBowRelease, mirrored for the predicted
-- arrow (BowShotCases compares the two). ammoSpeed: multiplier, absent or 0 = none. 0 for a bow without a speed.
function ShotPath.launchSpeed(bowSpeed: any, ammoSpeed: any, held: number, drawTime: any): number
	if not isFinite(bowSpeed) or bowSpeed <= 0 then
		return 0
	end
	local alpha = math.clamp(held / math.max(0.01, if isFinite(drawTime) then drawTime else 1), 0, 1)
	local scale = ShotPath.MIN_DRAW_SCALE + (1 - ShotPath.MIN_DRAW_SCALE) * alpha
	return (if isFinite(ammoSpeed) and ammoSpeed > 0 then bowSpeed * ammoSpeed else bowSpeed) * scale
end

-- Studs from `point` to the nearest waypoint; math.huge without one.
function ShotPath.nearestDistance(path: { any }, point: any): number
	local best = math.huge
	for _, waypoint in ipairs(path) do
		best = math.min(best, (waypoint - point).Magnitude)
	end
	return best
end

-- Length of the path and the direction of its last segment that has a length (nil without one).
local function measure(path: { any }): (number, any)
	local total = 0
	local last: any = nil
	for index = 2, #path do
		local segment = path[index] - path[index - 1]
		local length = segment.Magnitude
		total += length
		if length > 0 then
			last = segment / length
		end
	end
	return total, last
end

-- Seconds from the release until the shown shot stands on its last point (the end of positionAt); 0 for anything it
-- cannot use. The path may be longer than MAX_POINTS (CombatResult is not thinned out).
function ShotPath.duration(path: any, speed: any): number
	if type(path) ~= "table" or not isFinite(speed) or speed <= 0 then
		return 0
	end
	for _, point in ipairs(path) do
		if not isPoint(point) then
			return 0
		end
	end
	return math.min((measure(path)) / speed, ShotPath.FLIGHT_CAP)
end

-- Where the shot is `t` seconds after the release: position, unit direction of the current segment, done. The speed along
-- the path is constant, so that the whole path takes min(length / speed, flightCap). Starts at path[1]; done means
-- it stands on the last point. Input it cannot use (no length, speed <= 0, NaN) is done at once, with direction nil
-- when the path has none.
function ShotPath.positionAt(path: { any }, speed: any, t: any, flightCap: any?): (any, any, boolean)
	local total, last = measure(path)
	local cap = if isFinite(flightCap) and (flightCap :: any) > 0
		then flightCap :: any
		else ShotPath.FLIGHT_CAP
	if last == nil or not isFinite(total) or not isFinite(speed) or speed <= 0 or not isFinite(t) then
		return path[#path], if isFinite(total) then last else nil, true
	end
	local duration = math.min(total / speed, cap)
	if t >= duration then
		return path[#path], last, true
	end
	local left = total * math.max(0, t) / duration
	for index = 2, #path do
		local segment = path[index] - path[index - 1]
		local length = segment.Magnitude
		if length > 0 then
			if left < length then
				return path[index - 1] + segment * (left / length), segment / length, false
			end
			left -= length
		end
	end
	return path[#path], last, false -- rounding: the sum of the lengths was used up a hair early
end

return table.freeze(ShotPath)
