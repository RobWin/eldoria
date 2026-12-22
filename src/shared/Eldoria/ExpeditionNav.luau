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

-- The glyph pointing to the offset (dx, dz) for a camera that looks along (lookX, lookZ).
function ExpeditionNav.arrow(dx: number, dz: number, lookX: number, lookZ: number): string
	local ahead = dx * lookX + dz * lookZ
	local right = dz * lookX - dx * lookZ
	local eighth = math.floor(math.atan2(right, ahead) / (math.pi / 4) + 0.5)
	return ARROWS[eighth % 8 + 1]
end

return ExpeditionNav
