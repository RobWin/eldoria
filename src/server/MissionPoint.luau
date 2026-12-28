--!strict
-- The one extra extraction point a mission may give a single player (issue #443: the Lantern Bridge). Pure: no Roblox
-- services, no state. ExpeditionWorld asks through read() for its range check and for the published points; the
-- extraction itself stays the one existing path. A hook that throws or returns anything but a finite position
-- means "no point": the global extraction points are never affected.

export type Point = { x: number, y: number, z: number }

local MissionPoint = {}

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

-- target.extractPoint(player) through a pcall. Second value: the error text of a throw, for the log.
function MissionPoint.read(target: any, player: any): (Point?, string?)
	if target == nil then
		return nil, nil
	end
	local ok, point = pcall(function(): any
		return target.extractPoint(player)
	end)
	if not ok then
		return nil, tostring(point)
	end
	if type(point) ~= "table" or not (isFinite(point.x) and isFinite(point.y) and isFinite(point.z)) then
		return nil, nil
	end
	return { x = point.x, y = point.y, z = point.z }, nil
end

-- Horizontal, like the range of the realm's own extraction points.
function MissionPoint.inRange(point: Point?, x: number, z: number, radius: number): boolean
	if point == nil then
		return false
	end
	local dx, dz = point.x - x, point.z - z
	return dx * dx + dz * dz <= radius * radius
end

-- The published list { { x, y, z }, ... } of one player: a new list, `base` is not changed.
function MissionPoint.with(base: { { number } }, point: Point?): { { number } }
	local list = table.clone(base)
	if point then
		table.insert(list, { point.x, point.y, point.z })
	end
	return list
end

return MissionPoint
