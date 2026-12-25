--!strict
-- Trial: dense forest floor in two rectangles of the combined place "four" (pure, no requires, no Instances).
-- The client (ForestScatter) shows it around the camera only; nothing of it is saved in the map except the plant
-- templates and one keep-out mask per rectangle (tools/studio/vr_forestscatter.luau). Presentation only: nothing here
-- collides or decides anything.
--
--   plan(rect, ix, iz, mask)      -> items of one cell, the same for the same seed; {} where nothing may grow
--   blocked(rect, mask, x, z, r)  -> true when a plant of radius r would touch something that stays free
--   encodeMask / decodeMask       -> the baked occupancy of buildings, doors, markers and footpaths, 1 bit per 8 studs
--   groundAllowed(material, ny)   -> forest floor only; roads, water and rock are other materials
--
-- ROADS, starts and camps are design data (vr_landscape.ROADS and the map plan); the test compares the roads with
-- vr_landscape. All densities and caps are placeholders until somebody has looked at them.

export type Species = {
	assetId: number,
	source: string, -- id in assets/catalog
	size: { number }, -- studs: X, height, Z
	triangles: number,
	lie: string, -- "stand" = upright, "flat" = turned to the ground normal, "log" = laid over four ground points
	sink: number, -- part of the height below the ground
}
export type Item = {
	id: string,
	x: number,
	z: number,
	yaw: number,
	scale: number,
	radius: number,
}
export type Disc = { x: number, z: number, r: number }
export type Rect = {
	id: string,
	region: string,
	x0: number,
	z0: number,
	x1: number,
	z1: number,
	seed: number,
	woodSeed: number,
	threshold: number,
	mix: { { any } },
	carpet: { { any } }?,
	roads: { string },
	keepOut: { Disc },
}
export type Mask = { [number]: boolean }

local Rules = {}

Rules.PLACE = "four"
Rules.FOLDER = "EldoriaForestScatter" -- in ReplicatedStorage, written by the bake tool
Rules.VERSION = 1

Rules.CELL = 32
Rules.RADIUS = 150 -- studs from the camera to the middle of a cell
Rules.KEEP_RADIUS = 174 -- a shown cell stays until here, so a step back does not rebuild it
Rules.MAX_PER_CELL = 24
Rules.MAX_PLANTS = 1600 -- shown at the same time; one MeshPart (and its SurfaceAppearance) each
Rules.MAX_POOL = 400 -- hidden plants kept for reuse, all species together
Rules.RAYS_PER_STEP = 40
Rules.PLACES_PER_STEP = 12
Rules.SECONDS_PER_STEP = 0.001
Rules.RETRY_SECONDS = 1 -- for a cell whose terrain is not streamed in yet

Rules.MASK_GRID = 8
Rules.ROAD_PAD = 3
Rules.PART_PAD = 3
Rules.DOOR_RADIUS = 14
Rules.MIN_NORMAL_Y = math.cos(math.rad(30))
Rules.LOG_MAX_GAP = 1.2 -- studs between a log and the ground under its ends

-- Keep-out radius of a marker (CollectionService tag); a larger Radius attribute wins.
Rules.MARKERS = table.freeze({
	RunStart = 40,
	SpawnZone = 40,
	ExtractionPoint = 40,
	EnemyCamp = 60,
	LootContainer = 14,
	EldoriaOpenable = Rules.DOOR_RADIUS,
} :: { [string]: number })

local function species(
	assetId: number,
	source: string,
	x: number,
	y: number,
	z: number,
	triangles: number,
	lie: string,
	sink: number
): Species
	return {
		assetId = assetId,
		source = source,
		size = { x, y, z },
		triangles = triangles,
		lie = lie,
		sink = sink,
	}
end

-- Current uploads of the catalog. No broadleaf tree or sapling: their atlas renders white in this place.
Rules.SPECIES = {
	litter = species(98929012624070, "env-veg-leaf-litter-a", 9.13, 0.21, 8.81, 112, "flat", 0),
	moss = species(112150641702501, "env-veg-moss-patch", 10.93, 0.62, 10.29, 80, "flat", 0.15),
	root = species(118950044912968, "env-veg-root-patch", 10.89, 1.51, 12.32, 557, "flat", 0.15),
	fernA = species(107779797942188, "env-veg-fern-a", 5.98, 1.63, 7.1, 594, "stand", 0.06),
	fernB = species(119889635506776, "env-veg-fern-b", 8.2, 3.28, 7.67, 888, "stand", 0.06),
	berry = species(134184671208510, "env-veg-berry-bush-b", 9.62, 6.83, 9.58, 1838, "stand", 0.05),
	holly = species(80745584390458, "env-veg-holly-a", 9.56, 7.58, 8.58, 2312, "stand", 0.05),
	mushroom = species(109298413761237, "env-veg-mushroom-cluster", 4.3, 1.09, 5.64, 1248, "stand", 0.08),
	log = species(121662082124646, "env-greenvale-log", 14.61, 3.86, 5.17, 216, "log", 0.12),
	bluebell = species(100818645552220, "env-veg-bluebell", 7.76, 2.12, 6.89, 1644, "stand", 0.06),
	petals = species(89890818743236, "env-veg-petal-litter", 8.65, 0.23, 8.27, 112, "flat", 0),
	moonbell = species(101662922082118, "env-veg-moonbell", 5.98, 2.19, 6.63, 1476, "stand", 0.06),
	starberry = species(86380342453646, "env-veg-starberry-bush-a", 9.24, 5.72, 7.03, 1834, "stand", 0.05),
	lumenHazel = species(89865408396064, "env-veg-lumen-hazel", 14.02, 12.25, 15.42, 1072, "stand", 0.03),
	silverLog = species(81005046341528, "env-veg-war-fallen-log-elf", 15.53, 3.07, 10.22, 281, "log", 0.12),
} :: { [string]: Species }

-- Mix rows: { species, plants per full cell, smallest scale, largest scale }. Order = who gets the space first.
Rules.RECTS = {
	{
		id = "human",
		region = "humans",
		x0 = -2560,
		z0 = 6784,
		x1 = -1536,
		z1 = 7808,
		seed = 5101,
		woodSeed = 1101, -- seed and threshold of vr_landscape, so the floor lies under the planted woods
		threshold = -0.02,
		mix = {
			{ "log", 0.4, 0.8, 1.4 },
			{ "berry", 1.4, 0.7, 1.2 },
			{ "holly", 0.8, 0.7, 1.1 },
			{ "root", 0.6, 0.7, 1.1 },
			{ "fernB", 4, 0.7, 1.3 },
			{ "fernA", 5, 0.8, 1.4 },
			{ "mushroom", 0.6, 0.8, 1.2 },
			{ "moss", 1.6, 0.7, 1.2 },
			{ "litter", 5, 0.9, 1.5 },
		},
		roads = {
			"20:-2200,7500,-2000,7500",
			"20:-2000,7500,-1920,7500,-1888,7507,-1835,7524,-1784,7546,-1217,7829",
			"14:-2660,7526,-2500,7500",
			"14:-2500,7500,-2000,7500",
			"14:-2639,7120,-2500,7250",
			"14:-2500,7250,-2500,7500",
			"14:-2500,6960,-2500,7250",
		},
		keepOut = {
			{ x = -2200, z = 7500, r = 40 }, -- start_08
			{ x = -2500, z = 6900, r = 60 }, -- camp_29 and its loot
		},
	},
	{
		id = "elf",
		region = "elves",
		x0 = -7552,
		z0 = -1664,
		x1 = -6528,
		z1 = -640,
		seed = 5203,
		woodSeed = 2203,
		threshold = -0.1,
		mix = {
			{ "silverLog", 0.3, 0.8, 1.3 },
			{ "lumenHazel", 0.4, 0.6, 1 },
			{ "starberry", 1, 0.7, 1.2 },
			{ "bluebell", 2.5, 0.8, 1.2 },
			{ "fernB", 3, 0.7, 1.3 },
			{ "fernA", 4, 0.8, 1.4 },
			{ "moonbell", 1, 0.8, 1.2 },
			{ "moss", 2, 0.7, 1.2 },
			{ "petals", 1.5, 0.9, 1.4 },
			{ "litter", 2, 0.9, 1.4 },
		},
		-- The bluebell carpet: large connected patches between the ferns.
		carpet = {
			{ "silverLog", 0.2, 0.8, 1.3 },
			{ "bluebell", 17, 0.85, 1.25 },
			{ "fernA", 2, 0.8, 1.2 },
			{ "moonbell", 0.8, 0.8, 1.2 },
			{ "petals", 1.5, 0.9, 1.4 },
			{ "moss", 1, 0.7, 1.2 },
		},
		roads = {
			"28:-6693,-1731,-6625,-1625",
			"28:-6625,-1625,-6000,-375",
			"20:-7500,-1400,-7419,-1464,-7392,-1480,-7355,-1495,-7324,-1500,-7125,-1500",
			"20:-7125,-1500,-6926,-1500,-6886,-1507,-6833,-1524,-6782,-1546,-6625,-1625",
			"14:-7045,-1285,-7125,-1375",
			"14:-7125,-1375,-7125,-1500",
			"14:-7223,-888,-7240,-959,-7248,-1015,-7250,-1079,-7245,-1103,-7226,-1164,-7204,-1216,-7125,-1375",
		},
		keepOut = {
			{ x = -7500, z = -1400, r = 40 }, -- start_11
			{ x = -7005.3, z = -1239.7, r = 60 }, -- camp_21 and its loot
			{ x = -7209, z = -830, r = 60 }, -- camp_22 and its loot
			{ x = -6800, z = -1900, r = 200 }, -- village_laubruh
		},
	},
} :: { Rect }

-- ---------------------------------------------------------------------------------------------- geometry

type Segment = { x: number, z: number, dx: number, dz: number, len2: number, half: number }
local segmentCache: { [any]: { Segment } } = {}

local function segmentsOf(rect: Rect): { Segment }
	local cached = segmentCache[rect]
	if cached ~= nil then
		return cached
	end
	local list: { Segment } = {}
	for _, text in rect.roads do
		local width, points = string.match(text, "^(%d+):(.*)$")
		local numbers: { number } = {}
		for number in string.gmatch(points :: string, "[^,]+") do
			table.insert(numbers, tonumber(number) :: number)
		end
		for i = 1, #numbers - 3, 2 do
			local dx, dz = numbers[i + 2] - numbers[i], numbers[i + 3] - numbers[i + 1]
			table.insert(list, {
				x = numbers[i],
				z = numbers[i + 1],
				dx = dx,
				dz = dz,
				len2 = dx * dx + dz * dz,
				half = (tonumber(width) :: number) / 2,
			})
		end
	end
	segmentCache[rect] = list
	return list
end

-- Distance to the nearest road edge, negative on the road.
function Rules.roadDistance(rect: Rect, x: number, z: number): number
	local best = math.huge
	for _, s in segmentsOf(rect) do
		local t = if s.len2 > 0 then math.clamp(((x - s.x) * s.dx + (z - s.z) * s.dz) / s.len2, 0, 1) else 0
		local dx, dz = x - s.x - s.dx * t, z - s.z - s.dz * t
		best = math.min(best, math.sqrt(dx * dx + dz * dz) - s.half)
	end
	return best
end

local function maskColumns(rect: Rect): (number, number)
	return (rect.x1 - rect.x0) // Rules.MASK_GRID, (rect.z1 - rect.z0) // Rules.MASK_GRID
end

-- Rows from north to south, one hex digit per four fields from west to east; a set bit is blocked.
function Rules.encodeMask(rect: Rect, isBlocked: (ix: number, iz: number) -> boolean): string
	local columns, rows = maskColumns(rect)
	local out: { string } = {}
	for iz = 0, rows - 1 do
		for ix = 0, columns - 1, 4 do
			local digit = 0
			for bit = 0, 3 do
				if isBlocked(ix + bit, iz) then
					digit += 2 ^ bit
				end
			end
			table.insert(out, string.format("%x", digit))
		end
	end
	return table.concat(out)
end

-- nil when the text does not belong to this rectangle; the caller then shows nothing there.
function Rules.decodeMask(rect: Rect, text: any): Mask?
	local columns, rows = maskColumns(rect)
	if type(text) ~= "string" or #text ~= columns / 4 * rows or string.find(text, "[^0-9a-f]") then
		return nil
	end
	local mask: Mask = {}
	for i = 1, #text do
		local digit = tonumber(string.sub(text, i, i), 16) :: number
		if digit ~= 0 then
			local row, column = (i - 1) // (columns / 4), (i - 1) % (columns / 4) * 4
			for bit = 0, 3 do
				if bit32.btest(digit, bit32.lshift(1, bit)) then
					mask[row * columns + column + bit] = true
				end
			end
		end
	end
	return mask
end

-- Text that ties a baked mask to this data; a changed rectangle needs a new bake.
function Rules.maskKey(rect: Rect): string
	return string.format("%d:%d,%d,%d,%d", Rules.VERSION, rect.x0, rect.z0, rect.x1, rect.z1)
end

local function maskHit(rect: Rect, mask: Mask, x: number, z: number, radius: number): boolean
	local grid = Rules.MASK_GRID
	local columns, rows = maskColumns(rect)
	for iz = (z - radius - rect.z0) // grid, (z + radius - rect.z0) // grid do
		for ix = (x - radius - rect.x0) // grid, (x + radius - rect.x0) // grid do
			if ix >= 0 and iz >= 0 and ix < columns and iz < rows and mask[iz * columns + ix] then
				return true
			end
		end
	end
	return false
end

function Rules.blocked(rect: Rect, mask: Mask, x: number, z: number, radius: number): boolean
	if x - radius < rect.x0 or x + radius > rect.x1 or z - radius < rect.z0 or z + radius > rect.z1 then
		return true
	end
	for _, disc in rect.keepOut do
		if (x - disc.x) ^ 2 + (z - disc.z) ^ 2 < (disc.r + radius) ^ 2 then
			return true
		end
	end
	return maskHit(rect, mask, x, z, radius) or Rules.roadDistance(rect, x, z) < Rules.ROAD_PAD + radius
end

-- Forest floor only: roads and footpaths are Cobblestone, Sand, Ground or Mud, water is Water.
function Rules.groundAllowed(material: string, normalY: number): boolean
	return (material == "LeafyGrass" or material == "Grass") and normalY >= Rules.MIN_NORMAL_Y
end

-- ---------------------------------------------------------------------------------------------- plan

local function newRng(seed: number): () -> number
	local state = seed % 2147483646 + 1
	local function float(): number
		state = state * 48271 % 2147483647
		return state / 2147483647
	end
	for _ = 1, 4 do
		float()
	end
	return float
end

local function noise(x: number, z: number, size: number, seed: number): number
	return math.noise(x / size + 0.37, z / size + 0.61, seed * 0.137)
end

-- The wood noise of vr_landscape.
function Rules.isWood(rect: Rect, x: number, z: number): boolean
	return noise(x, z, 430, rect.woodSeed) + 0.45 * noise(x, z, 140, rect.woodSeed + 1) > rect.threshold
end

function Rules.isCarpet(rect: Rect, x: number, z: number): boolean
	return rect.carpet ~= nil and noise(x, z, 170, rect.seed) > 0.02
end

function Rules.itemRadius(id: string, scale: number): number
	local size = Rules.SPECIES[id].size
	return math.max(size[1], size[3]) / 2 * scale
end

function Rules.plan(rect: Rect, ix: number, iz: number, mask: Mask): { Item }
	local cell = Rules.CELL
	local x0, z0 = rect.x0 + ix * cell, rect.z0 + iz * cell
	local items: { Item } = {}
	if ix < 0 or iz < 0 or x0 + cell > rect.x1 or z0 + cell > rect.z1 then
		return items
	end
	local cx, cz = x0 + cell / 2, z0 + cell / 2
	local float = newRng(rect.seed * 7919 + ix * 5003 + iz * 104729)
	-- Thin out towards the edge of the trial, so it does not end in a line.
	local edge = math.min(cx - rect.x0, rect.x1 - cx, cz - rect.z0, rect.z1 - cz)
	local dense = math.clamp(edge / 96, 0.15, 1) * (0.8 + 0.4 * float())
	local mix = if Rules.isCarpet(rect, cx, cz) then rect.carpet :: { { any } } else rect.mix
	for _, row in mix do
		local id = row[1] :: string
		local lie = Rules.SPECIES[id].lie
		local count = math.floor(row[2] * dense + float())
		for _ = 1, count do
			for _ = 1, 4 do -- tries to find a free spot
				local x, z = x0 + float() * cell, z0 + float() * cell
				local scale = row[3] + (row[4] - row[3]) * float()
				local yaw = float() * 2 * math.pi
				local radius = Rules.itemRadius(id, scale)
				local free = Rules.isWood(rect, x, z) and not Rules.blocked(rect, mask, x, z, radius)
				if free and lie ~= "flat" then
					for _, other in items do
						local otherLie = Rules.SPECIES[other.id].lie
						-- Foliage may interlock; flat patches lie below everything.
						local need = (radius + other.radius)
							* (if lie == "log" or otherLie == "log" then 0.8 else 0.5)
						if otherLie ~= "flat" and (x - other.x) ^ 2 + (z - other.z) ^ 2 < need * need then
							free = false
							break
						end
					end
				end
				if free then
					table.insert(items, { id = id, x = x, z = z, yaw = yaw, scale = scale, radius = radius })
					break
				end
			end
			if #items >= Rules.MAX_PER_CELL then
				return items
			end
		end
	end
	return items
end

-- Cells whose middle is within radius of (x, z), nearest first: { rect, ix, iz, distance }.
function Rules.cellsNear(x: number, z: number, radius: number, rects: { Rect }?): { any }
	local list = {}
	local cell = Rules.CELL
	for _, rect in rects or Rules.RECTS do
		local columns, rows = (rect.x1 - rect.x0) // cell, (rect.z1 - rect.z0) // cell
		for ix = math.max(0, (x - radius - rect.x0) // cell), math.min(columns - 1, (x + radius - rect.x0) // cell) do
			for iz = math.max(0, (z - radius - rect.z0) // cell), math.min(rows - 1, (z + radius - rect.z0) // cell) do
				local dx, dz = rect.x0 + (ix + 0.5) * cell - x, rect.z0 + (iz + 0.5) * cell - z
				local distance = math.sqrt(dx * dx + dz * dz)
				if distance <= radius then
					table.insert(list, { rect = rect, ix = ix, iz = iz, distance = distance })
				end
			end
		end
	end
	table.sort(list, function(a, b)
		if a.distance ~= b.distance then
			return a.distance < b.distance
		end
		return a.ix * 4096 + a.iz < b.ix * 4096 + b.iz
	end)
	return list
end

return Rules
