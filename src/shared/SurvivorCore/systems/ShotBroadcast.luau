--!strict
--[[
	ShotBroadcast — who sees a shot and what is sent, without Instances, so the Lune tests load this file directly.
	Require-free. Combat (server) is the caller: it collects the positions and fires the remote. Presentation only:
	nothing here takes part in the hit.

	payload(path, speed) -> { path, speed } or nil when the shot cannot be shown
	recipients(candidates, path, radius, shooter) -> players, in the order of `candidates`
]]

local ShotBroadcast = {}

ShotBroadcast.MAX_POINTS = 48 -- waypoints per message (12 bytes each)
ShotBroadcast.DEFAULT_RADIUS = 250 -- studs

-- `position` is nil for a player without a living character.
export type Candidate = { player: any, position: any }

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and math.abs(n) ~= math.huge
end

local function isFinitePoint(p: any): boolean
	return isFinite(p.X) and isFinite(p.Y) and isFinite(p.Z)
end

-- The configured radius, or the default for anything but a finite number >= 0.
function ShotBroadcast.radius(value: any): number
	return if isFinite(value) and value >= 0 then value else ShotBroadcast.DEFAULT_RADIUS
end

-- At most `cap` (>= 2) points, evenly spread over the indices; the first and the last point always stay.
function ShotBroadcast.downsample(path: { any }, cap: number): { any }
	local count = #path
	if count <= cap then
		return table.clone(path)
	end
	local out = table.create(cap)
	for index = 0, cap - 1 do
		out[index + 1] = path[1 + math.floor(index * (count - 1) / (cap - 1) + 0.5)]
	end
	return out
end

function ShotBroadcast.payload(path: { any }, speed: any): { path: { any }, speed: number }?
	if #path < 2 or not isFinite(speed) or speed <= 0 then
		return nil
	end
	for _, point in ipairs(path) do
		if not isFinitePoint(point) then
			return nil
		end
	end
	return { path = ShotBroadcast.downsample(path, ShotBroadcast.MAX_POINTS), speed = speed }
end

local function isWithin(a: any, b: any, radius: number): boolean
	local x, y, z = a.X - b.X, a.Y - b.Y, a.Z - b.Z
	return x * x + y * y + z * z <= radius * radius -- NaN fails
end

-- Everyone within `radius` of the first or the last point of the path, and the shooter in any case.
function ShotBroadcast.recipients(candidates: { Candidate }, path: { any }, radius: number, shooter: any): { any }
	local out: { any } = {}
	local origin, impact = path[1], path[#path]
	for _, candidate in ipairs(candidates) do
		local position = candidate.position
		if
			candidate.player == shooter
			or (
				position ~= nil
				and origin ~= nil
				and (isWithin(position, origin, radius) or isWithin(position, impact, radius))
			)
		then
			table.insert(out, candidate.player)
		end
	end
	return out
end

return ShotBroadcast
