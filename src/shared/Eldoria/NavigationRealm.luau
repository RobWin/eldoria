--!strict
--[[
	Eldoria navigation realm helpers: pure, no Instances, no requires (dependencies injected).
	Validates realm data, samples the baked grid into pixels, and decides which POIs the map shows.
	The raster writes RGBA bytes into a caller-owned buffer (EditableImage:WritePixelsBuffer layout).
]]

local NavigationRealm = {}

-- 64-char height alphabet: index 0 = lowest baked height, 63 = highest.
NavigationRealm.HEIGHT_ALPHABET = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"

-- class char -> {r, g, b} (terrain style)
NavigationRealm.CLASS_COLORS = {
	g = { 96, 140, 70 }, -- grass
	f = { 62, 105, 58 }, -- forest
	s = { 214, 196, 140 }, -- sand
	d = { 128, 100, 70 }, -- dirt, road
	r = { 125, 122, 118 }, -- rock
	n = { 235, 240, 245 }, -- snow
	a = { 70, 66, 64 }, -- ash, basalt
	l = { 220, 90, 30 }, -- lava
	w = { 60, 110, 170 }, -- water
	o = { 150, 140, 120 }, -- other
} :: { [string]: { number } }

-- Terrain material name -> class char (shared by GenerateNavMap and the run-time survey); else "o".
NavigationRealm.CLASS_OF_MATERIAL = {
	Grass = "g",
	LeafyGrass = "f",
	Ground = "d",
	Mud = "d",
	Sand = "s",
	Sandstone = "s",
	Rock = "r",
	Slate = "r",
	Basalt = "a",
	CrackedLava = "l",
	Asphalt = "a",
	Snow = "n",
	Glacier = "n",
	Ice = "n",
	Water = "w",
} :: { [string]: string }

local PAPER = { 222, 205, 165 }
local HEIGHT_INDEX: { [string]: number } = {}
for i = 1, #NavigationRealm.HEIGHT_ALPHABET do
	HEIGHT_INDEX[string.sub(NavigationRealm.HEIGHT_ALPHABET, i, i)] = i - 1
end

function NavigationRealm.heightValue(ch: string): number
	return (HEIGHT_INDEX[ch] or 0) / 63
end

-- Returns true, or false plus a reason. `isValidExtents` is injected (NavigationMath.validExtents).
function NavigationRealm.validate(realm: any, isValidExtents: (any) -> boolean): (boolean, string?)
	if type(realm) ~= "table" or type(realm.id) ~= "string" then
		return false, "bad_realm"
	end
	if not isValidExtents(realm.extents) then
		return false, "bad_extents"
	end
	local w, h = realm.gridWidth, realm.gridHeight
	if
		type(w) ~= "number"
		or type(h) ~= "number"
		or w < 0
		or h < 0
		or w % 1 ~= 0
		or h % 1 ~= 0
		or w > 512
		or h > 512
	then
		return false, "bad_grid_size"
	end
	if
		type(realm.classes) ~= "table"
		or type(realm.heights) ~= "table"
		or #realm.classes ~= h
		or #realm.heights ~= h
	then
		return false, "bad_grid_rows"
	end
	for row = 1, h do
		local c, hs = realm.classes[row], realm.heights[row]
		if type(c) ~= "string" or type(hs) ~= "string" or #c ~= w or #hs ~= w then
			return false, "bad_grid_row_" .. row
		end
	end
	local seen: { [string]: boolean } = {}
	for _, poi in ipairs(realm.pois or {}) do
		if type(poi) ~= "table" or type(poi.id) ~= "string" or type(poi.name) ~= "string" or seen[poi.id] then
			return false, "bad_poi"
		end
		seen[poi.id] = true
		if type(poi.x) ~= "number" or type(poi.z) ~= "number" or poi.x ~= poi.x or poi.z ~= poi.z then
			return false, "bad_poi_position"
		end
		if poi.landmark ~= nil and type(poi.landmark) ~= "boolean" then
			return false, "bad_poi_landmark"
		end
		if poi.discovery ~= "known" and poi.discovery ~= "discover" then
			return false, "bad_poi_discovery"
		end
		if type(poi.radius) ~= "number" or poi.radius ~= poi.radius or poi.radius < 0 then
			return false, "bad_poi_radius"
		end
	end
	return true, nil
end

local function shade(base: { number }, height: number): (number, number, number)
	local k = 0.75 + 0.5 * height
	return math.clamp(base[1] * k, 0, 255), math.clamp(base[2] * k, 0, 255), math.clamp(base[3] * k, 0, 255)
end

-- Colour of a class char at a height value (0-1) as r, g, b. style "terrain" or "paper".
local function colorOf(style: string, cls: string, hv: number): (number, number, number)
	local base = NavigationRealm.CLASS_COLORS[cls] or NavigationRealm.CLASS_COLORS.o
	local r, g, b = shade(base, hv)
	if style == "paper" then
		-- Ink wash on parchment: luminance only, water as a lighter wash, no saturated terrain colours.
		local lum = (r * 0.3 + g * 0.59 + b * 0.11) / 255
		local pr, pg, pb =
			PAPER[1] * (0.55 + 0.45 * lum), PAPER[2] * (0.55 + 0.45 * lum), PAPER[3] * (0.55 + 0.45 * lum)
		if cls == "w" then
			pr, pg, pb = pr * 0.9, pg * 0.95, pb
		end
		return pr, pg, pb
	end
	return r, g, b
end

-- False for an empty grid and for a grid that is water ("w") at the lowest height everywhere, which is
-- what survey() publishes without any terrain. A flat all-water survey therefore also reads "no data".
function NavigationRealm.hasTerrainData(realm: any): boolean
	if realm.gridWidth == 0 or realm.gridHeight == 0 then
		return false
	end
	local lowest = string.sub(NavigationRealm.HEIGHT_ALPHABET, 1, 1)
	for row = 1, realm.gridHeight do
		if
			string.find(realm.classes[row], "[^w]") or string.find(realm.heights[row], "[^" .. lowest .. "]")
		then
			return true
		end
	end
	return false
end

-- Colour of one grid cell in the given style (shading by height included) as r, g, b.
local function cellColor(
	realm: any,
	style: string,
	col: number,
	row: number
): (number, number, number, number)
	local cls = string.sub(realm.classes[row], col, col)
	local hv = NavigationRealm.heightValue(string.sub(realm.heights[row], col, col))
	local r, g, b = colorOf(style, cls, hv)
	return r, g, b, hv
end

-- ===== fallback raster (no EditableImage): merged horizontal runs of equal colour =====
NavigationRealm.FALLBACK_SIZE = 128
NavigationRealm.FALLBACK_SMALL_SIZE = 64
NavigationRealm.FALLBACK_MAX_RUNS = 4096
NavigationRealm.FALLBACK_HEIGHT_LEVELS = 8

-- Removes isolated single-cell noise from a flat size x size array (index y * size + x + 1): a cell whose
-- eight neighbours ALL differ from it takes the most frequent neighbour value (first seen wins a tie).
-- One pass over the original, never a majority filter: lines one cell wide keep their cells, because
-- two neighbours along the line equal them. Border cells have no full neighbourhood and stay.
function NavigationRealm.despeckle(values: { any }, size: number): { any }
	local out = table.clone(values)
	for y = 1, size - 2 do
		for x = 1, size - 2 do
			local here = values[y * size + x + 1]
			local counts: { [any]: number } = {}
			local best, bestCount, same = nil, 0, false
			for dy = -1, 1 do
				for dx = -1, 1 do
					if dx ~= 0 or dy ~= 0 then
						local v = values[(y + dy) * size + x + dx + 1]
						if v == here then
							same = true
						else
							local n = (counts[v] or 0) + 1
							counts[v] = n
							if n > bestCount then
								best, bestCount = v, n
							end
						end
					end
				end
			end
			if not same and best ~= nil then
				out[y * size + x + 1] = best
			end
		end
	end
	return out
end

-- Merges horizontal runs of equal values of a flat size x size array into { x, y, len, value } (0-based).
function NavigationRealm.mergeRuns(values: { any }, size: number): { any }
	local runs = {}
	for y = 0, size - 1 do
		local start = 0
		local current = values[y * size + 1]
		for x = 1, size do
			local v = if x < size then values[y * size + x + 1] else nil
			if v ~= current then
				table.insert(runs, { x = start, y = y, len = x - start, value = current })
				start, current = x, v
			end
		end
	end
	return runs
end

-- Colour keys (r * 65536 + g * 256 + b) of a size x size sampling of the realm, height banded to
-- `levels` shades and class noise despeckled once. Empty grid: plain parchment.
local function fallbackColors(realm: any, style: string, size: number, levels: number): { number }
	local gw, gh = realm.gridWidth, realm.gridHeight
	local keys: { number } = {}
	if gw == 0 or gh == 0 then
		local key = PAPER[1] * 65536 + PAPER[2] * 256 + PAPER[3]
		for i = 1, size * size do
			keys[i] = key
		end
		return keys
	end
	local classes: { any } = {}
	local bands: { number } = {}
	for py = 0, size - 1 do
		local row = math.min(gh, math.floor(py / size * gh) + 1)
		for px = 0, size - 1 do
			local col = math.min(gw, math.floor(px / size * gw) + 1)
			local i = py * size + px + 1
			classes[i] = string.sub(realm.classes[row], col, col)
			local index = HEIGHT_INDEX[string.sub(realm.heights[row], col, col)] or 0
			bands[i] = math.min(levels - 1, math.floor(index / 64 * levels))
		end
	end
	classes = NavigationRealm.despeckle(classes, size)
	local cache: { [string]: number } = {}
	for i = 1, size * size do
		local cacheKey = classes[i] .. bands[i]
		local key = cache[cacheKey]
		if key == nil then
			local hv = if levels > 1 then bands[i] / (levels - 1) else 0.5
			local r, g, b = colorOf(style, classes[i], hv)
			key = math.floor(r + 0.5) * 65536 + math.floor(g + 0.5) * 256 + math.floor(b + 0.5)
			cache[cacheKey] = key
		end
		keys[i] = key
	end
	return keys
end

-- The fallback map as merged runs { x, y, len, r, g, b } over a size x size raster (0-based x, y).
-- Starts at FALLBACK_SIZE; when that needs more than maxRuns frames the 64 x 64 raster is used.
function NavigationRealm.fallbackRuns(realm: any, style: string, maxRuns: number?): ({ any }, number)
	local limit = maxRuns or NavigationRealm.FALLBACK_MAX_RUNS
	local size = NavigationRealm.FALLBACK_SIZE
	local runs = NavigationRealm.mergeRuns(
		fallbackColors(realm, style, size, NavigationRealm.FALLBACK_HEIGHT_LEVELS),
		size
	)
	if #runs > limit then
		size = NavigationRealm.FALLBACK_SMALL_SIZE
		runs = NavigationRealm.mergeRuns(
			fallbackColors(realm, style, size, NavigationRealm.FALLBACK_HEIGHT_LEVELS),
			size
		)
	end
	for _, run in runs do
		local key = run.value
		run.r, run.g, run.b = key // 65536, (key // 256) % 256, key % 256
		run.value = nil
	end
	return runs, size
end

-- Per-cell colours and heights, built once per grid and style (the grid tables are replaced, never edited,
-- so their identity tells when the cache is stale).
local cellCache: { [any]: any } = setmetatable({}, { __mode = "k" }) :: any

local function cellsFor(realm: any, style: string): any
	local entry = cellCache[realm]
	if
		entry ~= nil
		and entry.style == style
		and entry.classes == realm.classes
		and entry.heights == realm.heights
	then
		return entry
	end
	local gw, gh = realm.gridWidth, realm.gridHeight
	local cr, cg, cb, ch = {}, {}, {}, {}
	for row = 1, gh do
		for col = 1, gw do
			local i = (row - 1) * gw + col
			cr[i], cg[i], cb[i], ch[i] = cellColor(realm, style, col, row)
		end
	end
	entry =
		{ style = style, classes = realm.classes, heights = realm.heights, r = cr, g = cg, b = cb, h = ch }
	cellCache[realm] = entry
	return entry
end

-- Bilinear sample between cell centres (u, v in 0..1 over the whole map), lit from the north-west by the
-- slope of the heights so hills read as relief instead of flat blocks.
local HILL_GAIN = 5
local function sampleCells(entry: any, gw: number, gh: number, u: number, v: number): (number, number, number)
	local fx = math.clamp(u * gw - 0.5, 0, gw - 1)
	local fy = math.clamp(v * gh - 0.5, 0, gh - 1)
	local x0, y0 = math.floor(fx), math.floor(fy)
	local x1, y1 = math.min(x0 + 1, gw - 1), math.min(y0 + 1, gh - 1)
	local tx, ty = fx - x0, fy - y0
	local i00 = y0 * gw + x0 + 1
	local i10 = y0 * gw + x1 + 1
	local i01 = y1 * gw + x0 + 1
	local i11 = y1 * gw + x1 + 1
	local w00, w10, w01, w11 = (1 - tx) * (1 - ty), tx * (1 - ty), (1 - tx) * ty, tx * ty
	local cr, cg, cb, ch = entry.r, entry.g, entry.b, entry.h
	local r = cr[i00] * w00 + cr[i10] * w10 + cr[i01] * w01 + cr[i11] * w11
	local g = cg[i00] * w00 + cg[i10] * w10 + cg[i01] * w01 + cg[i11] * w11
	local b = cb[i00] * w00 + cb[i10] * w10 + cb[i01] * w01 + cb[i11] * w11
	-- Slope across the four cells (east minus west, south minus north); light from the north-west.
	local dx = (ch[i10] + ch[i11] - ch[i00] - ch[i01]) * 0.5
	local dz = (ch[i01] + ch[i11] - ch[i00] - ch[i10]) * 0.5
	local k = math.clamp(1 - (dx + dz) * HILL_GAIN, 0.7, 1.3)
	return math.clamp(r * k, 0, 255), math.clamp(g * k, 0, 255), math.clamp(b * k, 0, 255)
end

-- Colour of an image pixel (0-based px, py within width x height) as r, g, b. style "terrain" or "paper".
-- Smooth between cells (bilinear) with relief shading. An empty grid gives plain parchment.
function NavigationRealm.pixelColor(
	realm: any,
	style: string,
	px: number,
	py: number,
	width: number,
	height: number
): (number, number, number)
	local gw, gh = realm.gridWidth, realm.gridHeight
	if gw == 0 or gh == 0 then
		return PAPER[1], PAPER[2], PAPER[3]
	end
	return sampleCells(cellsFor(realm, style), gw, gh, (px + 0.5) / width, (py + 0.5) / height)
end

-- Fills `buf` (>= width*height*4 bytes) with RGBA pixels. `buffer` library functions are injected so the
-- module stays free of globals; writeu8 is the Luau buffer.writeu8. rowFrom/rowTo (0-based, inclusive)
-- limit the work to a band of rows so a caller can spread a large image over several frames.
function NavigationRealm.fillPixels(
	realm: any,
	style: string,
	buf: any,
	width: number,
	height: number,
	writeu8: (any, number, number) -> (),
	rowFrom: number?,
	rowTo: number?
)
	local first = math.max(rowFrom or 0, 0)
	local last = math.min(rowTo or (height - 1), height - 1)
	local i = first * width * 4
	for py = first, last do
		for px = 0, width - 1 do
			local r, g, b = NavigationRealm.pixelColor(realm, style, px, py, width, height)
			writeu8(buf, i, math.floor(r + 0.5))
			writeu8(buf, i + 1, math.floor(g + 0.5))
			writeu8(buf, i + 2, math.floor(b + 0.5))
			writeu8(buf, i + 3, 255)
			i += 4
		end
	end
end

-- Samples the terrain into a grid. probe(x, z) returns the height and material name under a cell centre,
-- or nil for no terrain (class "w", lowest height). pause() runs before every probe (frame budget).
-- Also returns how many cells have terrain and the span of their centres.
function NavigationRealm.survey(
	extents: any,
	width: number,
	height: number,
	probe: (number, number) -> (number?, string?),
	pause: () -> ()
): (any, any)
	local ys, classes = {}, {}
	local minY, maxY = math.huge, -math.huge
	local stats: any = { cells = 0, total = width * height }
	for row = 1, height do
		local z = extents.minZ + (row - 0.5) / height * (extents.maxZ - extents.minZ)
		for col = 1, width do
			local x = extents.minX + (col - 0.5) / width * (extents.maxX - extents.minX)
			pause()
			local y, material = probe(x, z)
			local i = (row - 1) * width + col
			if y == nil then
				classes[i] = "w"
			else
				ys[i] = y
				classes[i] = NavigationRealm.CLASS_OF_MATERIAL[material or ""] or "o"
				minY, maxY = math.min(minY, y), math.max(maxY, y)
				stats.cells += 1
				stats.minX, stats.maxX = math.min(stats.minX or x, x), math.max(stats.maxX or x, x)
				stats.minZ, stats.maxZ = math.min(stats.minZ or z, z), math.max(stats.maxZ or z, z)
			end
		end
	end
	local span = math.max(maxY - minY, 1)
	local grid = { gridWidth = width, gridHeight = height, classes = {}, heights = {} }
	for row = 1, height do
		local c, hs = {}, {}
		for col = 1, width do
			local i = (row - 1) * width + col
			local index = if ys[i] then math.floor((ys[i] - minY) / span * 63 + 0.5) else 0
			c[col] = classes[i]
			hs[col] = string.sub(NavigationRealm.HEIGHT_ALPHABET, index + 1, index + 1)
		end
		grid.classes[row] = table.concat(c)
		grid.heights[row] = table.concat(hs)
	end
	return grid, stats
end

-- A pause() for long loops: yields on the first call, then whenever `budget` seconds of the current
-- frame are used up.
function NavigationRealm.budgetedPause(clock: () -> number, yield: () -> (), budget: number): () -> ()
	local began: number? = nil
	return function()
		if began == nil or clock() - began >= budget then
			yield()
			began = clock()
		end
	end
end

-- One string for one StringValue: "WxH", then the class rows, then the height rows.
function NavigationRealm.encodeGrid(grid: any): string
	local lines = { grid.gridWidth .. "x" .. grid.gridHeight }
	for _, rows in ipairs({ grid.classes, grid.heights }) do
		for _, row in ipairs(rows) do
			table.insert(lines, row)
		end
	end
	return table.concat(lines, "\n")
end

-- Puts an encoded grid into `realm` when the result validates; else leaves it unchanged.
function NavigationRealm.applyGrid(realm: any, text: any, isValidExtents: (any) -> boolean): boolean
	if type(text) ~= "string" then
		return false
	end
	local lines = string.split(text, "\n")
	local w, h = string.match(lines[1], "^(%d+)x(%d+)$")
	local width, height = tonumber(w), tonumber(h)
	if width == nil or height == nil or width < 1 or height < 1 or #lines ~= 1 + 2 * height then
		return false
	end
	local classes, heights = {}, {}
	for row = 1, height do
		classes[row] = lines[1 + row]
		heights[row] = lines[1 + height + row]
	end
	local candidate = table.clone(realm)
	candidate.gridWidth, candidate.gridHeight = width, height
	candidate.classes, candidate.heights = classes, heights
	if not NavigationRealm.validate(candidate, isValidExtents) then
		return false
	end
	realm.gridWidth, realm.gridHeight = width, height
	realm.classes, realm.heights = classes, heights
	return true
end

-- Returns a function(points) -> the points outside the extents that it has not returned before.
function NavigationRealm.newOutsideReporter(
	extents: any,
	contains: (any, number, number) -> boolean
): ({ any }) -> { any }
	local seen: { [string]: boolean } = {}
	return function(points: { any }): { any }
		local out = {}
		for _, point in ipairs(points) do
			local key = point.x .. "," .. point.z
			if not seen[key] and not contains(extents, point.x, point.z) then
				seen[key] = true
				table.insert(out, point)
			end
		end
		return out
	end
end

-- Hardcore anti-probe: discovery on map open is allowed at most once per `interval` seconds.
function NavigationRealm.canDiscoverNow(lastTime: number?, now: number, interval: number): boolean
	return lastTime == nil or now - lastTime >= interval or now < lastTime
end

-- Marks every undiscovered POI inside its (capped) radius as discovered. `discovered` is a caller-owned
-- set { [poiId] = true }. Returns the number newly discovered.
function NavigationRealm.discover(
	realm: any,
	discovered: { [string]: boolean },
	x: number,
	z: number,
	maxRadius: number
): number
	local count = 0
	for _, poi in ipairs(realm.pois) do
		if poi.discovery == "discover" and not discovered[poi.id] then
			local radius = math.min(poi.radius, maxRadius)
			local dx, dz = poi.x - x, poi.z - z
			if dx * dx + dz * dz <= radius * radius then
				discovered[poi.id] = true
				count += 1
			end
		end
	end
	return count
end

-- Fills `out` (cleared first) with the POIs the map may show for the rules' poiMode and returns the count.
-- Hidden things never appear: only entries of realm.pois are ever considered.
function NavigationRealm.visiblePois(
	realm: any,
	discovered: { [string]: boolean },
	poiMode: string,
	out: { any }
): number
	table.clear(out)
	for _, poi in ipairs(realm.pois) do
		local known = poi.discovery == "known" and poiMode == "known_and_discovered"
		if known or poi.landmark == true or discovered[poi.id] == true then
			table.insert(out, poi)
		end
	end
	return #out
end

return NavigationRealm
