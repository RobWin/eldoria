--!strict
-- Pure waypoint helpers of the expedition HUD (no Roblox services; the JSON decoder is passed in).

local ExpeditionNav = {}

export type Point = { x: number, y: number, z: number }

-- Clockwise from straight ahead.
local ARROWS = { "↑", "↗", "→", "↘", "↓", "↙", "←", "↖" }

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- json: the player attribute ExpeditionExtractPoints, an array of [x, y, z]. Anything else gives no point.
function ExpeditionNav.parse(json: any, decode: (string) -> any): { Point }
	local points: { Point } = {}
	if type(json) ~= "string" then
		return points
	end
	local ok, list = pcall(decode, json)
	if not ok or type(list) ~= "table" then
		return points
	end
	for _, entry in ipairs(list) do
		if type(entry) == "table" and finite(entry[1]) and finite(entry[2]) and finite(entry[3]) then
			table.insert(points, { x = entry[1], y = entry[2], z = entry[3] })
		end
	end
	return points
end

-- The closest point on the ground plane and its distance, or nil.
function ExpeditionNav.nearest(points: { Point }, x: number, z: number): (Point?, number)
	local best: Point? = nil
	local distance = math.huge
	for _, point in ipairs(points) do
		local dx, dz = point.x - x, point.z - z
		local d = math.sqrt(dx * dx + dz * dz)
		if d < distance then
			best, distance = point, d
		end
	end
	return best, distance
end

-- The exit a map waypoint sits on (nearest one within radius), or nil.
function ExpeditionNav.onPoint(points: { Point }, x: number, z: number, radius: number): Point?
	local point, distance = ExpeditionNav.nearest(points, x, z)
	return if distance <= radius then point else nil
end

-- The exit the run HUD shows and its distance from (x, z): the one under the waypoint, else the nearest.
function ExpeditionNav.target(
	points: { Point },
	x: number,
	z: number,
	waypointX: number?,
	waypointZ: number?,
	radius: number
): (Point?, number)
	if waypointX ~= nil and waypointZ ~= nil then
		local point = ExpeditionNav.onPoint(points, waypointX, waypointZ, radius)
		if point ~= nil then
			local dx, dz = point.x - x, point.z - z
			return point, math.sqrt(dx * dx + dz * dz)
		end
	end
	return ExpeditionNav.nearest(points, x, z)
end

-- The glyph pointing to the offset (dx, dz) for a camera that looks along (lookX, lookZ).
function ExpeditionNav.arrow(dx: number, dz: number, lookX: number, lookZ: number): string
	local ahead = dx * lookX + dz * lookZ
	local right = dz * lookX - dx * lookZ
	local eighth = math.floor(math.atan2(right, ahead) / (math.pi / 4) + 0.5)
	return ARROWS[eighth % 8 + 1]
end

export type RingEntry = {
	angle: number,
	dx: number,
	dz: number,
	ex: number,
	ez: number,
	yaw: number,
	length: number,
}

-- `count` evenly spaced stations on a ground-plane circle of `radius` around a centre. Each has the
-- offset (dx, dz) from the centre, the offset (ex, ez) of the next station (the end of its ring segment),
-- the Y rotation (radians, for CFrame.Angles(0, yaw, 0)) that turns a part's X axis along the circle's
-- tangent, and the chord `length` to the next station. Pure: the HUD builds the ring marker from it.
function ExpeditionNav.ringLayout(radius: number, count: number): { RingEntry }
	local entries: { RingEntry } = {}
	if not finite(radius) or radius <= 0 or count < 3 or count % 1 ~= 0 then
		return entries
	end
	local length = 2 * radius * math.sin(math.pi / count)
	for i = 0, count - 1 do
		local angle = i / count * 2 * math.pi
		local nextAngle = (i + 1) % count / count * 2 * math.pi
		table.insert(entries, {
			angle = angle,
			dx = radius * math.cos(angle),
			dz = radius * math.sin(angle),
			ex = radius * math.cos(nextAngle),
			ez = radius * math.sin(nextAngle),
			yaw = -(angle + math.pi / 2),
			length = length,
		})
	end
	return entries
end

return ExpeditionNav
