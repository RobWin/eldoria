--!strict
-- Realm regions of the combined place "four" (pure, no requires, no Instances). The four polygons (x, z in studs)
-- are the region design data of the place: they tile the 16000 x 16000 map and are the same borders the planned
-- terrain follows. Used for client presentation (sky, fog, grade); no gameplay authority.
--
--   RealmRegions.weights(x, z)             -> { humans, elves, dwarves, orcs }   normalised, sums to 1, never all zero
--   RealmRegions.dominant(x, z, previous?) -> region key with hysteresis (previous stays until beaten by a margin)
--   RealmRegions.contains(region, x, z)    -> boolean     point inside the raw polygon (no blend)
--
-- Blend: the weight of a region falls linearly from 1 to 0 over BLEND (500) studs on each side of its border, measured
-- as the signed distance to the polygon (positive inside). Precedence dwarves > elves > orcs > humans decides
-- where polygons would overlap (a point inside a higher one drops the lower ones) and exact ties.
-- Positions outside +-8000 are clamped to the map edge first; non-finite input is treated as the map centre.
export type Weights = { humans: number, elves: number, dwarves: number, orcs: number }
type Point = { number }

local RealmRegions = {}

RealmRegions.HALF_EXTENT = 8000
RealmRegions.BLEND = 500 -- studs on each side of a border
RealmRegions.HYSTERESIS = 0.1 -- weight margin a new dominant region needs over the previous one

-- Precedence order (first wins).
RealmRegions.ORDER = table.freeze({ "dwarves", "elves", "orcs", "humans" })

local POLYGONS: { [string]: { Point } } = {
	dwarves = {
		{ -8000, -8000 },
		{ 8000, -8000 },
		{ 8000, -4300 },
		{ 4200, -3600 },
		{ 1200, -4200 },
		{ -2200, -3500 },
		{ -5200, -3900 },
		{ -8000, -3200 },
	},
	elves = {
		{ -8000, -3200 },
		{ -5200, -3900 },
		{ -2200, -3500 },
		{ -1800, -800 },
		{ -2600, 1800 },
		{ -1900, 4400 },
		{ -3200, 8000 },
		{ -8000, 8000 },
	},
	humans = {
		{ -2200, -3500 },
		{ 1200, -4200 },
		{ 2000, -1500 },
		{ 1200, 1200 },
		{ 2600, 3600 },
		{ 2000, 8000 },
		{ -3200, 8000 },
		{ -1900, 4400 },
		{ -2600, 1800 },
		{ -1800, -800 },
	},
	orcs = {
		{ 1200, -4200 },
		{ 4200, -3600 },
		{ 8000, -4300 },
		{ 8000, 8000 },
		{ 2000, 8000 },
		{ 2600, 3600 },
		{ 1200, 1200 },
		{ 2000, -1500 },
	},
}

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function clampPosition(x: any, z: any): (number, number)
	local limit = RealmRegions.HALF_EXTENT
	local cx = if finite(x) then math.clamp(x, -limit, limit) else 0
	local cz = if finite(z) then math.clamp(z, -limit, limit) else 0
	return cx, cz
end

local function insidePolygon(polygon: { Point }, x: number, z: number): boolean
	local inside = false
	local count = #polygon
	local j = count
	for i = 1, count do
		local a, b = polygon[i], polygon[j]
		if (a[2] > z) ~= (b[2] > z) and x < (b[1] - a[1]) * (z - a[2]) / (b[2] - a[2]) + a[1] then
			inside = not inside
		end
		j = i
	end
	return inside
end

local function distanceToEdges(polygon: { Point }, x: number, z: number): number
	local best = math.huge
	local count = #polygon
	local j = count
	for i = 1, count do
		local a, b = polygon[i], polygon[j]
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local lengthSq = dx * dx + dz * dz
		local t = if lengthSq > 0 then math.clamp(((x - a[1]) * dx + (z - a[2]) * dz) / lengthSq, 0, 1) else 0
		local px, pz = a[1] + t * dx - x, a[2] + t * dz - z
		best = math.min(best, math.sqrt(px * px + pz * pz))
		j = i
	end
	return best
end

-- Signed distance in studs, positive inside the polygon.
local function signedDistance(region: string, x: number, z: number): number
	local polygon = POLYGONS[region]
	local distance = distanceToEdges(polygon, x, z)
	return if insidePolygon(polygon, x, z) then distance else -distance
end

function RealmRegions.contains(region: string, x: number, z: number): boolean
	local polygon = POLYGONS[region]
	if polygon == nil then
		return false
	end
	local cx, cz = clampPosition(x, z)
	return insidePolygon(polygon, cx, cz)
end

function RealmRegions.weights(x: number, z: number): Weights
	local cx, cz = clampPosition(x, z)
	local raw: { [string]: number } = {}
	local distances: { [string]: number } = {}
	local blocked = false -- a higher-precedence polygon already contains the point
	local total = 0
	for _, region in ipairs(RealmRegions.ORDER) do
		local distance = signedDistance(region, cx, cz)
		distances[region] = distance
		local weight = math.clamp(0.5 + distance / (2 * RealmRegions.BLEND), 0, 1)
		if blocked and distance > 0 then
			weight = 0
		end
		if distance > 0 then
			blocked = true
		end
		raw[region] = weight
		total += weight
	end
	if total <= 0 then
		-- Cannot happen for polygons that tile the map; keep the result valid anyway: the closest region wins.
		local best = RealmRegions.ORDER[1]
		for _, region in ipairs(RealmRegions.ORDER) do
			if distances[region] > distances[best] then
				best = region
			end
		end
		raw[best] = 1
		total = 1
	end
	return {
		humans = raw.humans / total,
		elves = raw.elves / total,
		dwarves = raw.dwarves / total,
		orcs = raw.orcs / total,
	}
end

-- Highest weight; ties go to the higher precedence. A valid `previous` stays unless another region leads it by
-- more than HYSTERESIS, so standing on a border does not flip the sky.
function RealmRegions.dominant(x: number, z: number, previous: string?): string
	local weights = RealmRegions.weights(x, z) :: any
	local best = RealmRegions.ORDER[1]
	for _, region in ipairs(RealmRegions.ORDER) do
		if weights[region] > weights[best] then
			best = region
		end
	end
	if previous ~= nil and previous ~= best and weights[previous] ~= nil then
		if weights[best] - weights[previous] <= RealmRegions.HYSTERESIS then
			return previous
		end
	end
	return best
end

return table.freeze(RealmRegions)
