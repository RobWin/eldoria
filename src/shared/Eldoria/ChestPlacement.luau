--!strict
-- Pure loot chest placement (no Roblox services). Picks a spot where a chest stands on open terrain:
-- the configured XZ first, then deterministic square rings (4 stud steps up to 40). All world queries
-- are injected probes, so the rules run in Lune with fakes.
--   terrainAt(x, z)           -> terrain surface height, or nil (no terrain or water)
--   firstSolidIsTerrain(x, z) -> true when the first collidable thing from above is terrain (not a canopy or roof)
--   isClear(centre)           -> true when the chest volume at its body centre is free of other solids
-- Samples: the centre plus the four corners of the chest body footprint. The LOWEST terrain height is the
-- chest bottom; a larger height spread than MAX_SPREAD means a slope and the spot is rejected.

export type Vec = { x: number, y: number, z: number }
export type Probes = {
	terrainAt: (x: number, z: number) -> number?,
	firstSolidIsTerrain: (x: number, z: number) -> boolean,
	isClear: (centre: Vec) -> boolean,
}

local ChestPlacement = {}

ChestPlacement.BODY_SIZE_X = 4.5
ChestPlacement.BODY_SIZE_Y = 2.5
ChestPlacement.BODY_SIZE_Z = 3
ChestPlacement.MAX_SPREAD = 2
ChestPlacement.RING_STEP = 4
ChestPlacement.MAX_RADIUS = 40
-- Indoor placement next to an authored marker (selectOnFloor).
ChestPlacement.FLOOR_STEP = 2
ChestPlacement.FLOOR_RADIUS = 6
ChestPlacement.FLOOR_SPREAD = 0.25
ChestPlacement.FLOOR_START = 2 -- rays start this far above the marker, below a normal ceiling
ChestPlacement.FLOOR_DEPTH = 14

-- Deterministic candidate XZ offsets: {0, 0} first, then ring r = 4, 8 ... 40 (Chebyshev distance),
-- each ring ordered by dx then dz ascending. Bounded: 1 + 8 * (1 + ... + 10) = 441 entries.
function ChestPlacement.candidateOffsets(ringStep: number?, maxRadius: number?): { { number } }
	local out: { { number } } = { { 0, 0 } }
	local step = ringStep or ChestPlacement.RING_STEP
	local limit = maxRadius or ChestPlacement.MAX_RADIUS
	local r = step
	while r <= limit do
		local dx = -r
		while dx <= r do
			local dz = -r
			while dz <= r do
				if math.max(math.abs(dx), math.abs(dz)) == r then
					table.insert(out, { dx, dz })
				end
				dz += step
			end
			dx += step
		end
		r += step
	end
	return out
end

-- Footprint samples around (x, z): centre first, then the four body corners.
local function samples(x: number, z: number): { { number } }
	local hx = ChestPlacement.BODY_SIZE_X / 2
	local hz = ChestPlacement.BODY_SIZE_Z / 2
	return {
		{ x, z },
		{ x - hx, z - hz },
		{ x + hx, z - hz },
		{ x - hx, z + hz },
		{ x + hx, z + hz },
	}
end

-- Returns the body-bottom position {x, y, z} for one exact XZ, or nil when it is not acceptable.
function ChestPlacement.evaluate(x: number, z: number, probes: Probes): Vec?
	local lowest = math.huge
	local highest = -math.huge
	for _, s in ipairs(samples(x, z)) do
		local sx, sz = s[1], s[2]
		local y = probes.terrainAt(sx, sz)
		if y == nil or y ~= y or y == math.huge or y == -math.huge then
			return nil
		end
		if not probes.firstSolidIsTerrain(sx, sz) then
			return nil
		end
		lowest = math.min(lowest, y)
		highest = math.max(highest, y)
	end
	if highest - lowest > ChestPlacement.MAX_SPREAD then
		return nil
	end
	local centre = { x = x, y = lowest + ChestPlacement.BODY_SIZE_Y / 2, z = z }
	if not probes.isClear(centre) then
		return nil
	end
	return { x = x, y = lowest, z = z }
end

-- First acceptable position over the candidate offsets, or nil when nothing is free.
function ChestPlacement.select(x: number, z: number, probes: Probes): Vec?
	for _, offset in ipairs(ChestPlacement.candidateOffsets()) do
		local found = ChestPlacement.evaluate(x + offset[1], z + offset[2], probes)
		if found then
			return found
		end
	end
	return nil
end

export type FloorProbes = {
	terrainAt: (x: number, z: number) -> number?,
	floorBelow: (x: number, y: number, z: number, depth: number) -> number?, -- first solid below y
	isClear: (centre: Vec) -> boolean,
}

-- Position on the flat floor right below an authored marker (for example inside a building), trying a few
-- studs around it, or nil. nil also for a marker below the terrain surface: its height is not trusted, and
-- the caller then uses select() on open terrain. authored = true (marker attribute Authored) trusts the height
-- also below the terrain surface, for rooms inside a mountain; everything else is checked as usual.
function ChestPlacement.selectOnFloor(marker: Vec, probes: FloorProbes, authored: boolean?): Vec?
	local surface = if authored then nil else probes.terrainAt(marker.x, marker.z)
	if surface ~= nil and surface > marker.y + ChestPlacement.FLOOR_START then
		return nil
	end
	local startY = marker.y + ChestPlacement.FLOOR_START
	for _, offset in
		ipairs(ChestPlacement.candidateOffsets(ChestPlacement.FLOOR_STEP, ChestPlacement.FLOOR_RADIUS))
	do
		local x, z = marker.x + offset[1], marker.z + offset[2]
		local lowest, highest = math.huge, -math.huge
		for _, s in ipairs(samples(x, z)) do
			local y = probes.floorBelow(s[1], startY, s[2], ChestPlacement.FLOOR_DEPTH)
			if y == nil then
				highest = math.huge
				break
			end
			lowest = math.min(lowest, y)
			highest = math.max(highest, y)
		end
		if
			highest - lowest <= ChestPlacement.FLOOR_SPREAD
			and probes.isClear({ x = x, y = lowest + ChestPlacement.BODY_SIZE_Y / 2, z = z })
		then
			return { x = x, y = lowest, z = z }
		end
	end
	return nil
end

return ChestPlacement
