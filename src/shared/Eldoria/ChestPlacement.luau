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

-- Deterministic candidate XZ offsets: {0, 0} first, then ring r = 4, 8 ... 40 (Chebyshev distance),
-- each ring ordered by dx then dz ascending. Bounded: 1 + 8 * (1 + ... + 10) = 441 entries.
function ChestPlacement.candidateOffsets(): { { number } }
	local out: { { number } } = { { 0, 0 } }
	local step = ChestPlacement.RING_STEP
	local r = step
	while r <= ChestPlacement.MAX_RADIUS do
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

return ChestPlacement
