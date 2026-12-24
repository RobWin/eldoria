-- Eldoria tools module: Vegetation (trees, bushes, rocks scattered over an area)
-- plan() is pure and deterministic per seed (plain Luau, no Roblox datatypes); apply()/remove() write into the
-- place. Self-contained on purpose: helpers are duplicated across the modules, no requires.

-- Seeded xorshift32 on plain arithmetic: identical numbers in Lune and in Studio.
local function newRng(seed)
	local state = bit32.bxor(math.floor(seed) % 4294967296, 0x9E3779B9)
	if state == 0 then
		state = 0x2545F491
	end
	local function raw()
		state = bit32.bxor(state, bit32.lshift(state, 13))
		state = bit32.bxor(state, bit32.rshift(state, 17))
		state = bit32.bxor(state, bit32.lshift(state, 5))
		return state
	end
	for _ = 1, 16 do
		raw()
	end
	local rng = {}
	function rng.float()
		return raw() / 4294967296
	end
	function rng.range(a, b)
		return a + (b - a) * raw() / 4294967296
	end
	function rng.int(n)
		return math.floor(raw() / 4294967296 * n) + 1
	end
	return rng
end

local function finite(n)
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

-- Missing or invalid values fall back to the default, numbers are clamped.
local function resolveParams(defs, params)
	local source = if type(params) == "table" then params else {}
	local out = {}
	for _, def in defs do
		local value = source[def.key]
		if def.type == "number" then
			if not finite(value) then
				value = def.default
			end
			if def.min ~= nil then
				value = math.max(value, def.min)
			end
			if def.max ~= nil then
				value = math.min(value, def.max)
			end
		elseif def.type == "boolean" then
			if type(value) ~= "boolean" then
				value = def.default
			end
		elseif def.options == nil or not table.find(def.options, value) then
			value = def.default
		end
		out[def.key] = value
	end
	return out
end

local function checkPoints(input, key, minCount, label)
	if type(input) ~= "table" or type(input[key]) ~= "table" then
		error("Eingabe fehlt: " .. label, 0)
	end
	local list = input[key]
	if #list < minCount then
		error("Zu wenige Punkte: " .. label, 0)
	end
	for i, pt in list do
		if type(pt) ~= "table" or not finite(pt.x) or not finite(pt.z) then
			error("Ungültiger Punkt Nr. " .. i .. " (x und z müssen endliche Zahlen sein).", 0)
		end
	end
	return list
end

local function heightAt(sampleHeight, x, z)
	local ok, h = pcall(sampleHeight, x, z)
	if ok and finite(h) then
		return h
	end
	return nil
end

-- Slope in degrees from central differences; nil when any sample is not finite.
local function slopeDeg(sampleHeight, x, z, step)
	local x1 = heightAt(sampleHeight, x - step, z)
	local x2 = heightAt(sampleHeight, x + step, z)
	local z1 = heightAt(sampleHeight, x, z - step)
	local z2 = heightAt(sampleHeight, x, z + step)
	if x1 == nil or x2 == nil or z1 == nil or z2 == nil then
		return nil
	end
	local gx = (x2 - x1) / (2 * step)
	local gz = (z2 - z1) / (2 * step)
	return math.deg(math.atan(math.sqrt(gx * gx + gz * gz)))
end

local ID = "vegetation"

-- Catalog: ids from assets/catalog/models/<id>.json ("current" Model ids), sizes (W, D, H studs) from
-- assets/specs, spacing / scale / slope from assets/specs/env-veg-scatter-guide.json. Rocks have no guide
-- entry: spacing is 0.7 x the longer side, scale 0.8-1.3, slope 40.
local CATALOG = {
	{
		id = "env-veg-oak-a",
		assetIds = { 71152783196400 },
		width = 35.58,
		depth = 29.49,
		height = 33.58,
		spacing = 28,
		scaleMin = 0.8,
		scaleMax = 1.25,
		maxSlope = 25,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-oak-b",
		assetIds = { 84763767374937 },
		width = 27.43,
		depth = 30.29,
		height = 41.18,
		spacing = 22,
		scaleMin = 0.8,
		scaleMax = 1.25,
		maxSlope = 25,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-birch-a",
		assetIds = { 129679881052829 },
		width = 20.12,
		depth = 22.53,
		height = 34.19,
		spacing = 14,
		scaleMin = 0.8,
		scaleMax = 1.2,
		maxSlope = 30,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-birch-b",
		assetIds = { 135583723115694 },
		width = 28.96,
		depth = 29.99,
		height = 28.96,
		spacing = 14,
		scaleMin = 0.8,
		scaleMax = 1.2,
		maxSlope = 30,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-silverleaf-tree-a",
		assetIds = { 130379500669815 },
		width = 30.77,
		depth = 37.02,
		height = 37.15,
		spacing = 24,
		scaleMin = 0.8,
		scaleMax = 1.25,
		maxSlope = 25,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-silverleaf-tree-b",
		assetIds = { 88077414425771 },
		width = 29.28,
		depth = 30.13,
		height = 45.49,
		spacing = 24,
		scaleMin = 0.8,
		scaleMax = 1.25,
		maxSlope = 25,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-blossom-tree",
		assetIds = { 70787150811350 },
		width = 21.82,
		depth = 23.23,
		height = 18.67,
		spacing = 20,
		scaleMin = 0.85,
		scaleMax = 1.2,
		maxSlope = 22,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-sapling-silver",
		assetIds = { 82440355551680 },
		width = 9.38,
		depth = 8.39,
		height = 12.77,
		spacing = 8,
		scaleMin = 0.7,
		scaleMax = 1.4,
		maxSlope = 35,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-spruce-small",
		assetIds = { 109783917366855 },
		width = 17.74,
		depth = 18.83,
		height = 33.79,
		spacing = 12,
		scaleMin = 0.8,
		scaleMax = 1.25,
		maxSlope = 40,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-spruce-large",
		assetIds = { 108531999537579 },
		width = 27.31,
		depth = 28,
		height = 60.27,
		spacing = 18,
		scaleMin = 0.8,
		scaleMax = 1.25,
		maxSlope = 40,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-mountain-pine-b",
		assetIds = { 71065461204513 },
		width = 22.88,
		depth = 22.17,
		height = 43.57,
		spacing = 12,
		scaleMin = 0.8,
		scaleMax = 1.25,
		maxSlope = 45,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-frost-birch",
		assetIds = { 84156095878910 },
		width = 18.62,
		depth = 18.32,
		height = 25.47,
		spacing = 12,
		scaleMin = 0.8,
		scaleMax = 1.2,
		maxSlope = 30,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-dead-tree-a",
		assetIds = { 93341784974299 },
		width = 19.2,
		depth = 21.99,
		height = 28.77,
		spacing = 20,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 35,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-dead-tree-b",
		assetIds = { 114282149489962 },
		width = 23.71,
		depth = 26.1,
		height = 23.08,
		spacing = 20,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 35,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-charred-tree-a",
		assetIds = { 74857771764059 },
		width = 20.04,
		depth = 18.29,
		height = 32.37,
		spacing = 28,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 35,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-thorn-tree",
		assetIds = { 89978883700284 },
		width = 33.79,
		depth = 33.73,
		height = 24.65,
		spacing = 18,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 30,
		kind = "tree",
		sink = 0.3,
	},
	{
		id = "env-veg-berry-bush-a",
		assetIds = { 106530394046734 },
		width = 6.53,
		depth = 8.54,
		height = 5.22,
		spacing = 6,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 30,
		kind = "bush",
		sink = 0.2,
	},
	{
		id = "env-veg-berry-bush-b",
		assetIds = { 134184671208510 },
		width = 9.62,
		depth = 9.58,
		height = 6.83,
		spacing = 6,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 30,
		kind = "bush",
		sink = 0.2,
	},
	{
		id = "env-veg-holly-a",
		assetIds = { 80745584390458 },
		width = 9.56,
		depth = 8.58,
		height = 7.58,
		spacing = 8,
		scaleMin = 0.8,
		scaleMax = 1.25,
		maxSlope = 30,
		kind = "bush",
		sink = 0.2,
	},
	{
		id = "env-veg-starberry-bush-a",
		assetIds = { 86380342453646 },
		width = 9.24,
		depth = 7.03,
		height = 5.72,
		spacing = 6,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 30,
		kind = "bush",
		sink = 0.2,
	},
	{
		id = "env-veg-starberry-bush-b",
		assetIds = { 93546891758293 },
		width = 11.95,
		depth = 11.76,
		height = 7.63,
		spacing = 6,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 30,
		kind = "bush",
		sink = 0.2,
	},
	{
		id = "env-veg-lumen-hazel",
		assetIds = { 89865408396064 },
		width = 14.02,
		depth = 15.42,
		height = 12.25,
		spacing = 9,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 30,
		kind = "bush",
		sink = 0.2,
	},
	{
		id = "env-veg-alpine-willow-a",
		assetIds = { 119720316484183 },
		width = 6.73,
		depth = 7.13,
		height = 3.56,
		spacing = 5,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 40,
		kind = "bush",
		sink = 0.2,
	},
	{
		id = "env-veg-alpine-willow-b",
		assetIds = { 86804204832894 },
		width = 9.27,
		depth = 8.75,
		height = 5.42,
		spacing = 5,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 40,
		kind = "bush",
		sink = 0.2,
	},
	{
		id = "env-veg-ash-scrub-a",
		assetIds = { 132048362898673 },
		width = 8.45,
		depth = 9.18,
		height = 5.17,
		spacing = 6,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 35,
		kind = "bush",
		sink = 0.2,
	},
	{
		id = "env-veg-ash-scrub-b",
		assetIds = { 76115835060914 },
		width = 11.49,
		depth = 12.03,
		height = 7.95,
		spacing = 6,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 35,
		kind = "bush",
		sink = 0.2,
	},
	{
		id = "env-veg-ember-thorn-a",
		assetIds = { 103704149694523 },
		width = 7.89,
		depth = 7.73,
		height = 4.13,
		spacing = 8,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 35,
		kind = "bush",
		sink = 0.2,
	},
	{
		id = "env-greenvale-rock-d",
		assetIds = { 103350145870707 },
		width = 9.31,
		depth = 6.35,
		height = 1.46,
		kind = "rock",
		sink = 0.4,
		spacing = 6.52,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 40,
	},
	{
		id = "env-greenvale-rock-e",
		assetIds = { 78410780581983 },
		width = 22.11,
		depth = 13.21,
		height = 7.95,
		kind = "rock",
		sink = 0.4,
		spacing = 15.47,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 40,
	},
	{
		id = "env-greenvale-rock-f",
		assetIds = { 86772221372155 },
		width = 10.09,
		depth = 7.93,
		height = 5.87,
		kind = "rock",
		sink = 0.4,
		spacing = 7.06,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 40,
	},
	{
		id = "env-ashlands-ash-boulder",
		assetIds = { 126641173786148 },
		width = 19.09,
		depth = 16.09,
		height = 8.11,
		kind = "rock",
		sink = 0.4,
		spacing = 13.36,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 40,
	},
	{
		id = "env-ashlands-lava-crust-rock",
		assetIds = { 99665057583736 },
		width = 21.67,
		depth = 16.71,
		height = 4.41,
		kind = "rock",
		sink = 0.4,
		spacing = 15.17,
		scaleMin = 0.8,
		scaleMax = 1.3,
		maxSlope = 40,
	},
}

local BY_ID = {}
for _, entry in CATALOG do
	BY_ID[entry.id] = entry
	entry.mode = if entry.kind == "bush" then "bush" elseif entry.kind == "tree" then "tree" else "solid"
end

local RAW_REALMS = {
	Menschen = {
		trees = { "env-veg-oak-a", "env-veg-oak-b", "env-veg-birch-a", "env-veg-birch-b" },
		bushes = { "env-veg-berry-bush-a", "env-veg-berry-bush-b", "env-veg-holly-a" },
		rocks = { "env-greenvale-rock-d", "env-greenvale-rock-e", "env-greenvale-rock-f" },
	},
	Elfen = {
		trees = {
			"env-veg-silverleaf-tree-a",
			"env-veg-silverleaf-tree-b",
			"env-veg-blossom-tree",
			"env-veg-sapling-silver",
		},
		bushes = { "env-veg-starberry-bush-a", "env-veg-starberry-bush-b", "env-veg-lumen-hazel" },
		rocks = { "env-greenvale-rock-d", "env-greenvale-rock-e", "env-greenvale-rock-f" },
		notes = { "Elfen: keine eigenen Felsen im Katalog, neutrale Greenvale-Felsen verwendet." },
	},
	Zwerge = {
		trees = {
			"env-veg-spruce-small",
			"env-veg-spruce-large",
			"env-veg-mountain-pine-b",
			"env-veg-frost-birch",
		},
		bushes = { "env-veg-alpine-willow-a", "env-veg-alpine-willow-b", "env-veg-holly-a" },
		rocks = { "env-greenvale-rock-d", "env-greenvale-rock-e", "env-greenvale-rock-f" },
		notes = { "Zwerge: keine eigenen Felsen im Katalog, neutrale Greenvale-Felsen verwendet." },
	},
	Orks = {
		trees = {
			"env-veg-dead-tree-a",
			"env-veg-dead-tree-b",
			"env-veg-charred-tree-a",
			"env-veg-thorn-tree",
		},
		bushes = { "env-veg-ash-scrub-a", "env-veg-ash-scrub-b", "env-veg-ember-thorn-a" },
		rocks = { "env-ashlands-ash-boulder", "env-ashlands-lava-crust-rock", "env-greenvale-rock-f" },
		notes = { "Orks: ein neutraler Greenvale-Fels (rock-f) ergänzt die Ashlands-Felsen." },
	},
}

local REALMS = {}
for name, raw in RAW_REALMS do
	local lists = { tree = {}, bush = {}, rock = {}, notes = raw.notes or {} }
	for _, kind in { { "tree", "trees" }, { "bush", "bushes" }, { "rock", "rocks" } } do
		for _, id in raw[kind[2]] do
			table.insert(lists[kind[1]], BY_ID[id])
		end
	end
	REALMS[name] = lists
end

local PARAMS = {
	{ key = "seed", label = "Zufallswert (Seed)", type = "number", default = 1, min = 0, max = 2147483647 },
	{
		key = "realm",
		label = "Reich",
		type = "choice",
		default = "Menschen",
		options = { "Menschen", "Elfen", "Zwerge", "Orks" },
	},
	{
		key = "treeDensity",
		label = "Bäume je 100x100 Studs",
		type = "number",
		default = 6,
		min = 0,
		max = 40,
	},
	{
		key = "bushDensity",
		label = "Büsche je 100x100 Studs",
		type = "number",
		default = 12,
		min = 0,
		max = 60,
	},
	{
		key = "rockDensity",
		label = "Felsen je 100x100 Studs",
		type = "number",
		default = 3,
		min = 0,
		max = 20,
	},
	{ key = "maxSlope", label = "Maximale Neigung (Grad)", type = "number", default = 30, min = 0, max = 60 },
	{ key = "clearance", label = "Zusatzabstand (Studs)", type = "number", default = 2, min = 0, max = 30 },
	{ key = "budget", label = "Budget (max. Objekte)", type = "number", default = 250, min = 1, max = 1500 },
}

-- Spacing radius: crowns may overlap, so it follows minSpacing (and never drops below the trunk).
local function radiusOf(entry, scale)
	local trunk = 0.045 * math.max(entry.width, entry.depth)
	return math.max(trunk, 0.35 * entry.spacing) * scale
end

-- Radius of the ground footprint used for the lowest-sample height.
local function footprintRadius(entry, scale)
	if entry.kind == "tree" then
		return math.max(0.5, 0.045 * math.max(entry.width, entry.depth)) * scale
	elseif entry.kind == "bush" then
		return 0.45 * math.min(entry.width, entry.depth) * scale
	end
	return 0.4 * math.min(entry.width, entry.depth) * scale
end

-- How far the bounding-box bottom lies below the plan height. Small items must not vanish on a slope, so the
-- sink never exceeds 15 percent of the scaled item height (trees keep their full sink).
local function sinkFor(entry, scale)
	return math.min(entry.sink, 0.15 * entry.height * scale)
end

-- Plan height: trees stand on the lowest footprint sample; bushes and rocks follow the centre sample but never
-- sit deeper than 30 percent of their scaled height below it.
local function planHeight(entry, scale, low, centre)
	if entry.kind == "tree" then
		return low
	end
	return math.max(low, centre - 0.3 * entry.height * scale)
end

local function insidePolygon(poly, x, z)
	local inside = false
	local j = #poly
	for i = 1, #poly do
		local a, b = poly[i], poly[j]
		if (a.z > z) ~= (b.z > z) and x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x then
			inside = not inside
		end
		j = i
	end
	return inside
end

local function polygonArea(poly)
	local sum = 0
	local j = #poly
	for i = 1, #poly do
		sum += (poly[j].x + poly[i].x) * (poly[j].z - poly[i].z)
		j = i
	end
	return math.abs(sum) / 2
end

local CATEGORY_ORDER = { "tree", "rock", "bush" }
local DENSITY_KEY = { tree = "treeDensity", bush = "bushDensity", rock = "rockDensity" }

local function planFor(params, input, sampleHeight)
	local p = resolveParams(PARAMS, params)
	local poly = checkPoints(input, "area", 3, "ein Gebiet mit mindestens 3 Punkten wird erwartet.")
	if type(sampleHeight) ~= "function" then
		error("Höhenfunktion fehlt.", 0)
	end
	local area = polygonArea(poly)
	if area <= 0 then
		error("Das Gebiet hat keine Fläche.", 0)
	end
	local rng = newRng(p.seed)
	local realm = REALMS[p.realm]
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for _, pt in poly do
		minX, maxX = math.min(minX, pt.x), math.max(maxX, pt.x)
		minZ, maxZ = math.min(minZ, pt.z), math.max(maxZ, pt.z)
	end

	local targets, requested = {}, 0
	for _, category in CATEGORY_ORDER do
		targets[category] = math.floor(p[DENSITY_KEY[category]] * area / 10000 + 0.5)
		requested += targets[category]
	end
	local capped = requested > p.budget
	if capped then
		for _, category in CATEGORY_ORDER do
			targets[category] = math.floor(targets[category] * p.budget / requested)
		end
	end

	local maxRadius = 1
	for _, category in CATEGORY_ORDER do
		for _, entry in realm[category] do
			maxRadius = math.max(maxRadius, radiusOf(entry, entry.scaleMax))
		end
	end
	local cell = 2 * maxRadius + p.clearance
	local hash = {}
	local items = {}
	local stats = {
		requested = requested,
		placed = 0,
		rejectedSlope = 0,
		rejectedSpacing = 0,
		rejectedHeight = 0,
		rejectedRise = 0,
		budgetCapped = capped,
	}

	local function crowded(x, z, radius)
		local cx, cz = math.floor(x / cell), math.floor(z / cell)
		for ix = cx - 1, cx + 1 do
			for iz = cz - 1, cz + 1 do
				local bucket = hash[ix .. ":" .. iz]
				if bucket ~= nil then
					for _, other in bucket do
						local need = radius + other.radius + p.clearance
						local dx, dz = x - other.x, z - other.z
						if dx * dx + dz * dz < need * need then
							return true
						end
					end
				end
			end
		end
		return false
	end

	local totalAttempts = 0
	local attemptCap = p.budget * 40 + 300
	for _, category in CATEGORY_ORDER do
		local list = realm[category]
		local target = targets[category]
		local placed, attempts = 0, 0
		local maxAttempts = target * 40 + 100
		while placed < target and attempts < maxAttempts and totalAttempts < attemptCap do
			attempts += 1
			totalAttempts += 1
			local x, z = rng.range(minX, maxX), rng.range(minZ, maxZ)
			local entry = list[rng.int(#list)]
			local scale = rng.range(entry.scaleMin, entry.scaleMax)
			local yaw = rng.range(0, 2 * math.pi)
			if insidePolygon(poly, x, z) then
				local radius = radiusOf(entry, scale)
				if crowded(x, z, radius) then
					stats.rejectedSpacing += 1
				else
					local slope = slopeDeg(sampleHeight, x, z, 2)
					if slope == nil then
						stats.rejectedHeight += 1
					elseif slope > math.min(p.maxSlope, entry.maxSlope) then
						stats.rejectedSlope += 1
					else
						local fr = footprintRadius(entry, scale)
						local centre = heightAt(sampleHeight, x, z)
						local low, high = centre, centre
						for k = 0, 7 do
							if low == nil or high == nil then
								break
							end
							local a = k * math.pi / 4
							local h = heightAt(sampleHeight, x + math.cos(a) * fr, z + math.sin(a) * fr)
							if h == nil then
								low, high = nil, nil
							else
								low, high = math.min(low, h), math.max(high, h)
							end
						end
						if low == nil or high == nil or centre == nil then
							stats.rejectedHeight += 1
						elseif entry.kind == "rock" and high - low > 0.5 * entry.height * scale then
							stats.rejectedRise += 1
						else
							placed += 1
							local item = {
								category = category,
								id = entry.id,
								x = x,
								y = planHeight(entry, scale, low, centre),
								z = z,
								yaw = yaw,
								scale = scale,
								radius = radius,
							}
							table.insert(items, item)
							local key = math.floor(x / cell) .. ":" .. math.floor(z / cell)
							hash[key] = hash[key] or {}
							table.insert(hash[key], item)
						end
					end
				end
			end
		end
	end
	stats.placed = #items

	local notes = {}
	for _, text in realm.notes do
		table.insert(notes, text)
	end
	return { seed = p.seed, realm = p.realm, items = items, stats = stats, notes = notes }
end

-- ---------------------------------------------------------------------------------------------------------
-- Studio side (apply/remove). Only the code below touches Instances.
-- ---------------------------------------------------------------------------------------------------------

local function service(services, name)
	local direct = if type(services) == "table" then services[name] else nil
	if direct ~= nil then
		return direct
	end
	local ok, found = pcall(function()
		return game:GetService(name)
	end)
	if ok then
		return found
	end
	return nil
end

local function safeDestroy(inst)
	if inst ~= nil then
		pcall(function()
			inst:Destroy()
		end)
	end
end

local function isEmpty(inst)
	local ok, count = pcall(function()
		return #inst:GetChildren()
	end)
	return ok and count == 0
end

local function eachPart(root, fn)
	if root:IsA("BasePart") then
		fn(root)
	end
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			fn(d)
		end
	end
end

-- Never keep scripts from loaded assets: only meshes and textures are wanted.
local function stripScripts(root)
	for _, d in root:GetDescendants() do
		if d:IsA("LuaSourceContainer") then
			d:Destroy()
		end
	end
end

local function asModel(inst)
	if inst:IsA("Model") then
		return inst
	end
	local wrapper = Instance.new("Model")
	wrapper.Name = inst.Name
	inst.Parent = wrapper
	return wrapper
end

local function newLoader(services, workspace)
	local assetService = service(services, "AssetService")
	local insertService = service(services, "InsertService")
	local storage = service(services, "ServerStorage")
	local cache, owned, seen = {}, {}, {}
	local loader = { notes = {} }

	function loader.note(message)
		if not seen[message] then
			seen[message] = true
			table.insert(loader.notes, message)
		end
	end

	-- Searches only the landscape folder and ServerStorage, never the tools' own output.
	local function findInPlace(name)
		local roots = {}
		local ok, land = pcall(function()
			return workspace:FindFirstChild("_Landscape")
		end)
		if ok and land ~= nil then
			table.insert(roots, land)
		end
		if storage ~= nil then
			table.insert(roots, storage)
		end
		for _, root in roots do
			local okFind, found = pcall(function()
				return root:FindFirstChild(name, true)
			end)
			if okFind and found ~= nil and found:IsA("Model") then
				return found
			end
		end
		return nil
	end

	local function fromAsset(assetIds)
		local reason = "keine Asset-ID"
		for _, assetId in assetIds or {} do
			if assetService ~= nil then
				local ok, res = pcall(function()
					return assetService:LoadAssetAsync(assetId)
				end)
				if ok and res ~= nil then
					return res
				end
				reason = tostring(res)
			end
			if insertService ~= nil then
				local ok, res = pcall(function()
					return insertService:LoadAsset(assetId)
				end)
				if ok and res ~= nil then
					return res
				end
				reason = tostring(res)
			end
		end
		return nil, string.sub(reason, 1, 80)
	end

	local function template(key, inPlaceName, assetIds)
		local hit = cache[key]
		if hit ~= nil then
			return hit
		end
		local result = {}
		local found = if inPlaceName ~= nil then findInPlace(inPlaceName) else nil
		if found ~= nil then
			result.model = found
			result.source = "inplace"
		else
			local loaded, reason = fromAsset(assetIds)
			if loaded ~= nil then
				local kids = loaded:GetChildren()
				local inner = loaded
				if #kids == 1 and kids[1]:IsA("Model") then
					inner = kids[1]
					inner.Parent = nil
					safeDestroy(loaded)
				end
				stripScripts(inner)
				result.model = asModel(inner)
				result.source = "asset"
				table.insert(owned, result.model)
			else
				result.reason = reason
			end
		end
		cache[key] = result
		return result
	end

	-- Returns a fresh clone and its source ("inplace" or "asset"), or nil and a reason.
	function loader.acquire(key, assetIds, inPlaceName)
		local entry = template(key, inPlaceName, assetIds)
		if entry.model == nil then
			return nil, entry.reason
		end
		local ok, clone = pcall(function()
			return entry.model:Clone()
		end)
		if not ok or clone == nil then
			return nil, "Clone fehlgeschlagen"
		end
		stripScripts(clone)
		return asModel(clone), entry.source
	end

	function loader.cleanup()
		for _, model in owned do
			safeDestroy(model)
		end
		table.clear(owned)
	end

	return loader
end

-- Folders the tools create carry this attribute, so a later removal (in any order) can still clean them up.
local CREATED_TAG = "CreatedByEldoriaScatter"
-- Foundation parts carry this attribute: other runs treat them as obstacles whatever their height.
local FOUNDATION_TAG = "EldoriaScatterFoundation"

local function isTagged(inst, tag)
	local ok, value = pcall(function()
		return inst:GetAttribute(tag)
	end)
	return ok and value == true
end

local function openRun(services, moduleId, seed)
	local workspace = service(services, "Workspace")
	if workspace == nil then
		error("Workspace ist nicht verfügbar.", 0)
	end
	local created = {}
	local root = workspace:FindFirstChild("EldoriaTools")
	if root == nil then
		root = Instance.new("Folder")
		root.Name = "EldoriaTools"
		root:SetAttribute(CREATED_TAG, true)
		root.Parent = workspace
		table.insert(created, root)
	end
	local folder = root:FindFirstChild(moduleId)
	if folder == nil then
		folder = Instance.new("Folder")
		folder.Name = moduleId
		folder:SetAttribute(CREATED_TAG, true)
		folder.Parent = root
		table.insert(created, folder)
	end
	local container = Instance.new("Folder")
	container.Name = string.format("%s-%d-%d", moduleId, math.floor(seed), #folder:GetChildren() + 1)
	container.Parent = folder
	local loader = newLoader(services, workspace)
	return {
		workspace = workspace,
		container = container,
		created = created,
		loader = loader,
		notes = loader.notes,
		placed = 0,
		placeholders = 0,
		skipped = 0,
	}
end

-- Destroys the run container, then the (at most two) parent folders that are empty now and were created by a run:
-- either by this one (`created`) or by another one (tagged). Parent refs are captured before the destroy.
local function undoRun(container, created)
	local candidates, seen, own = {}, {}, {}
	local function add(inst)
		if inst ~= nil and not seen[inst] then
			seen[inst] = true
			table.insert(candidates, inst)
		end
	end
	local ok, parent = pcall(function()
		return container.Parent
	end)
	local levels = 0
	while ok and parent ~= nil and levels < 2 do
		add(parent)
		levels += 1
		local current = parent
		ok, parent = pcall(function()
			return current.Parent
		end)
	end
	if type(created) == "table" then
		for _, inst in created do
			own[inst] = true
		end
		for i = #created, 1, -1 do
			add(created[i])
		end
	end
	safeDestroy(container)
	for _, inst in candidates do
		if (own[inst] or isTagged(inst, CREATED_TAG)) and isEmpty(inst) then
			safeDestroy(inst)
		end
	end
end

local function makeRecord(run, summary)
	return {
		container = run.container,
		created = run.created,
		placed = run.placed,
		placeholders = run.placeholders,
		skipped = run.skipped,
		notes = run.notes,
		summary = summary,
	}
end

local function removeRecord(record)
	if type(record) ~= "table" then
		return { summary = "Nichts zu entfernen." }
	end
	undoRun(record.container, record.created)
	return { summary = string.format("Entfernt: %d Objekte.", record.placed or 0) }
end

local function applyFlags(model, mode, keep)
	eachPart(model, function(part)
		part.Anchored = true
		part.CanTouch = false
		if keep then
			return
		end
		if mode == "solid" then
			part.CanCollide = true
		elseif mode == "collision" then
			part.CanCollide = true
			part.Transparency = 1
			part.CastShadow = false
		else
			part.CanCollide = false
			if mode == "bush" then
				part.CastShadow = false
			end
		end
	end)
end

local function scaleModel(model, scale)
	if scale ~= 1 then
		pcall(function()
			model:ScaleTo(scale)
		end)
	end
end

-- Pivot independent: the bounding-box bottom centre lands on target (after the yaw), then sinks by `sink`.
-- Returns the applied transform so a paired model can follow with the same one.
local function placeModel(model, target, yaw, sink)
	local boxCf, size = model:GetBoundingBox()
	local bottom = Vector3.new(boxCf.Position.X, boxCf.Position.Y - size.Y / 2, boxCf.Position.Z)
	local transform = CFrame.new(target.X, target.Y - sink, target.Z)
		* CFrame.Angles(0, yaw, 0)
		* CFrame.new(-bottom)
	model:PivotTo(transform * model:GetPivot())
	return transform
end

-- True when a collidable part (not terrain, not this run, not a ground plate) stands in the footprint.
local function overlapsWorld(run, cf, size, baseY)
	local ok, hit = pcall(function()
		local params = OverlapParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { run.workspace.Terrain, run.container }
		for _, part in run.workspace:GetPartBoundsInBox(cf, size, params) do
			if part.CanCollide and not part:IsA("Terrain") then
				local c, s = part.CFrame, part.Size
				local half = (
					math.abs(c.RightVector.Y) * s.X
					+ math.abs(c.UpVector.Y) * s.Y
					+ math.abs(c.LookVector.Y) * s.Z
				) / 2
				-- Foundations of other runs always block; other parts only when they rise above the ground.
				if isTagged(part, FOUNDATION_TAG) or c.Position.Y + half > baseY + 1 then
					return true
				end
			end
		end
		return false
	end)
	return ok and hit == true
end

-- Footprint box slightly shrunk, from one stud below the base up to 5.6 above it.
local function footprintBox(x, baseY, z, w, d, yaw)
	local cf = CFrame.new(x, baseY + 2.3, z) * CFrame.Angles(0, yaw, 0)
	return cf, Vector3.new(math.max(w * 0.9, 0.5), 6.6, math.max(d * 0.9, 0.5))
end

local function newPart(parent, name, size, cf, color, material, shape)
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanTouch = false
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Material = material
	if shape ~= nil then
		part.Shape = shape
	end
	if math.max(size.X, size.Y, size.Z) < 2 then
		part.CastShadow = false
	end
	part.Parent = parent
	return part
end

local function buildPlaceholder(entry)
	local model = Instance.new("Model")
	model.Name = entry.id
	local w, d, h = entry.width, entry.depth, entry.height
	if entry.kind == "tree" then
		local dia = math.max(1, 0.09 * w)
		local trunk = Vector3.new(h * 0.5, dia, dia)
		local upright = CFrame.new(0, h * 0.25, 0) * CFrame.Angles(0, 0, math.pi / 2)
		newPart(
			model,
			"Trunk",
			trunk,
			upright,
			Color3.fromRGB(96, 68, 44),
			Enum.Material.Wood,
			Enum.PartType.Cylinder
		)
		local crown = math.min(w, d, h * 0.8)
		newPart(
			model,
			"Crown",
			Vector3.new(crown, crown, crown),
			CFrame.new(0, h - crown / 2, 0),
			Color3.fromRGB(70, 110, 56),
			Enum.Material.Grass,
			Enum.PartType.Ball
		)
	elseif entry.kind == "bush" then
		local size = Vector3.new(w * 0.8, h, d * 0.8)
		newPart(model, "Bush", size, CFrame.new(0, h / 2, 0), Color3.fromRGB(64, 98, 52), Enum.Material.Grass)
	else
		newPart(
			model,
			"Rock",
			Vector3.new(w, h, d),
			CFrame.new(0, h / 2, 0),
			Color3.fromRGB(118, 116, 110),
			Enum.Material.Slate
		)
	end
	return model
end

-- Ground footprint used for the overlap check (trees only block with the trunk, crowns may overlap).
local function footprintSize(entry, scale)
	if entry.kind == "tree" then
		local dia = math.max(1, 0.09 * entry.width * scale)
		return dia, dia
	elseif entry.kind == "bush" then
		return 0.5 * entry.width * scale, 0.5 * entry.depth * scale
	end
	return 0.8 * entry.width * scale, 0.8 * entry.depth * scale
end

-- Invisible upright trunk cylinder (axis = the part's X) so crowns never block but the trunk does.
local function addTrunk(model, entry, item)
	local sink = sinkFor(entry, item.scale)
	local dia = math.max(1, 0.09 * entry.width * item.scale)
	local height = 0.4 * entry.height * item.scale
	local trunk = Instance.new("Part")
	trunk.Name = "TrunkCollider"
	trunk.Shape = Enum.PartType.Cylinder
	trunk.Size = Vector3.new(height, dia, dia)
	trunk.CFrame = CFrame.new(item.x, item.y - sink + height / 2, item.z) * CFrame.Angles(0, 0, math.pi / 2)
	trunk.Anchored = true
	trunk.CanCollide = true
	trunk.CanTouch = false
	trunk.Transparency = 1
	trunk.CastShadow = false
	trunk.Parent = model
end

local function apply(plan, services)
	local run = openRun(services, ID, plan.seed)
	local overlapped = 0
	local ok, err = pcall(function()
		for _, text in plan.notes or {} do
			run.loader.note(text)
		end
		local processed = 0
		for _, item in plan.items do
			processed += 1
			if processed % 50 == 0 and task ~= nil then
				task.wait()
			end
			local entry = BY_ID[item.id]
			if entry == nil then
				run.skipped += 1
				run.loader.note("Unbekannter Katalogeintrag übersprungen: " .. tostring(item.id))
				continue
			end
			local sink = sinkFor(entry, item.scale)
			local baseY = item.y - sink
			local fw, fd = footprintSize(entry, item.scale)
			local boxCf, boxSize = footprintBox(item.x, baseY, item.z, fw, fd, item.yaw)
			if overlapsWorld(run, boxCf, boxSize, baseY) then
				run.skipped += 1
				overlapped += 1
				continue
			end
			local model, source = run.loader.acquire(entry.id, entry.assetIds, entry.id)
			if model == nil then
				run.loader.note(string.format("Platzhalter: %s (%s)", entry.id, tostring(source)))
				model = buildPlaceholder(entry)
				source = "placeholder"
				run.placeholders += 1
			end
			scaleModel(model, item.scale)
			placeModel(model, Vector3.new(item.x, item.y, item.z), item.yaw, sink)
			applyFlags(model, entry.mode, source == "inplace")
			if entry.kind == "tree" and source ~= "inplace" then
				addTrunk(model, entry, item)
			end
			model.Parent = run.container
			run.placed += 1
		end
	end)
	run.loader.cleanup()
	if not ok then
		undoRun(run.container, run.created)
		error(err, 0)
	end
	local summary = string.format(
		"Vegetation (%s): %d platziert, davon %d Platzhalter; %d übersprungen (Überlappung: %d); "
			.. "Plan: %d Hang, %d Abstand abgelehnt%s.",
		tostring(plan.realm),
		run.placed,
		run.placeholders,
		run.skipped,
		overlapped,
		plan.stats.rejectedSlope,
		plan.stats.rejectedSpacing,
		if plan.stats.budgetCapped then ", Budget begrenzt" else ""
	)
	return makeRecord(run, summary)
end

local function remove(record)
	return removeRecord(record)
end

return {
	id = ID,
	title = "Vegetation",
	inputs = "area",
	params = PARAMS,
	plan = planFor,
	apply = apply,
	remove = remove,
	catalog = CATALOG,
	realms = REALMS,
	sinkFor = sinkFor,
	footprintRadius = footprintRadius,
}
