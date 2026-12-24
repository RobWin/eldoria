--!nocheck
-- mapedge: surrounds a rectangular play area with a mountain ring or a coast/sea, selectable per side,
-- so players can neither see nor walk into the void behind the terrain.
-- North = -Z, east = +X.
--
-- plan() is pure (no Instances, no Roblox datatypes, deterministic from the seed param) and Lune-testable.
-- apply() writes native terrain voxels tile by tile; remove() restores them from the saved backups.
--
-- Assumptions and limits:
--   * sampleHeight(x, z) must return the SOLID ground height and ignore water.
--   * Backups are TerrainRegions in ServerStorage/EldoriaToolsBackups/mapedge. They are saved with the place
--     (up to about 900 MB): use remove (Entfernen) or delete them before publishing.
--   * Backups survive a plugin reload; remove() works from them and does not need the apply() record.
--   * Voxel budget is capped at 300e6 (MAX_VOXELS). Mountain tiles are 1.34 * berghoehe tall above the ground, so
--     berghoehe around 300 with a sea side on a 16000 map can exceed the cap; plan() then errors before
--     anything is written.
--   * Dev tool only, not game runtime.

local TILE = 256 -- max tile edge in studs
local CELL = 4 -- terrain cell size in studs
local EDGE_STEP = 8 -- ground sample spacing along the play-area boundary
local MAX_TILE_HEIGHT = 1024
local MAX_VOXELS = 300e6
local BACKUP_BYTES_PER_VOXEL = 3
local WALL_THICKNESS = 8
local WALL_SEGMENT = 2048
local WALL_MAX_HEIGHT = 2048
-- Highest mountain surface above ground: 1.3 (max amp) * berghoehe + 0.04 * berghoehe (detail noise).
local MOUNTAIN_TOP = 1.34
local SURFACE_LAYER = 12 -- depth of the surface material layer in studs
-- Default terrain material slot indices (verified in Studio).
local GRASS, SAND, ROCK, SNOW = 2, 6, 8, 10
local CHOICES = { "Gebirge", "Meer", "Kein" }

local function sideParam(key, label)
	return { key = key, label = label, type = "choice", default = "Gebirge", options = CHOICES }
end

local PARAMS = {
	sideParam("norden", "Norden (-Z)"),
	sideParam("sueden", "Sueden (+Z)"),
	sideParam("osten", "Osten (+X)"),
	sideParam("westen", "Westen (-X)"),
	{ key = "breite", label = "Breite des Rings", type = "number", default = 512, min = 256, max = 2048 },
	{ key = "berghoehe", label = "Berghoehe", type = "number", default = 220, min = 64, max = 512 },
	{ key = "meerestiefe", label = "Meerestiefe", type = "number", default = 32, min = 8, max = 128 },
	{
		key = "wasserhoehe",
		label = "Wasserhoehe (relativ)",
		type = "number",
		default = -2,
		min = -32,
		max = 0,
	},
	{ key = "strandbreite", label = "Strandbreite", type = "number", default = 160, min = 32, max = 512 },
	{ key = "horizontfelsen", label = "Felsen am Horizont (Meer)", type = "boolean", default = true },
	{ key = "barriere", label = "Unsichtbare Barriere", type = "boolean", default = true },
	{ key = "meeresspiegel_fest", label = "Fester Meeresspiegel", type = "boolean", default = false },
	{
		key = "meeresspiegel",
		label = "Meeresspiegel (Y)",
		type = "number",
		default = 0,
		min = -512,
		max = 512,
	},
	{ key = "seed", label = "Seed", type = "number", default = 7, min = 0, max = 99999 },
}

local function clamp(v, lo, hi)
	return math.max(lo, math.min(hi, v))
end

local function smooth(t)
	return t * t * (3 - 2 * t)
end

local function isFinite(v)
	return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

local function snapDown(v)
	return math.floor(v / CELL) * CELL
end

local function snapUp(v)
	return math.ceil(v / CELL) * CELL
end

-- Deterministic lattice hash in [0,1); products stay below 2^53.
local function hash(ix, iz, seed)
	local h = (ix * 73856093 + iz * 19349663 + seed * 83492791) % 2147483647
	h = (h * 48271) % 2147483647
	h = (h * 48271 + 12345) % 2147483647
	return h / 2147483647
end

local function noise(x, z, seed, scale)
	local fx, fz = x / scale, z / scale
	local ix, iz = math.floor(fx), math.floor(fz)
	local tx, tz = smooth(fx - ix), smooth(fz - iz)
	local a = hash(ix, iz, seed) * (1 - tx) + hash(ix + 1, iz, seed) * tx
	local b = hash(ix, iz + 1, seed) * (1 - tx) + hash(ix + 1, iz + 1, seed) * tx
	return a * (1 - tz) + b * tz
end

local function normalizeParams(raw)
	raw = raw or {}
	local out = {}
	for _, def in PARAMS do
		local v = raw[def.key]
		if def.type == "number" then
			v = isFinite(v) and clamp(v, def.min, def.max) or def.default
		elseif def.type == "boolean" then
			if type(v) ~= "boolean" then
				v = def.default
			end
		else
			if v == nil then
				v = def.default
			elseif not table.find(def.options, v) then
				error(`mapedge: ungueltige Auswahl '{tostring(v)}' fuer {def.key}`)
			end
		end
		out[def.key] = v
	end
	out.breite = math.max(CELL, math.floor(out.breite / CELL + 0.5) * CELL)
	return out
end

-- Bounding box (x/z) and mean y of any table of {x,y,z} points, also {min=,max=}.
local function areaBounds(input)
	local area = input and input.area
	assert(type(area) == "table", "mapedge: input.area fehlt")
	local points = area
	if area.min and area.max then
		points = { area.min, area.max }
	end
	local minX, maxX, minZ, maxZ, sumY, n = math.huge, -math.huge, math.huge, -math.huge, 0, 0
	for _, p in points do
		if type(p) == "table" and isFinite(p.x) and isFinite(p.z) then
			minX, maxX = math.min(minX, p.x), math.max(maxX, p.x)
			minZ, maxZ = math.min(minZ, p.z), math.max(maxZ, p.z)
			sumY += isFinite(p.y) and p.y or 0
			n += 1
		end
	end
	assert(n > 0, "mapedge: keine Punkte im Bereich")
	return {
		minX = snapDown(minX),
		maxX = snapUp(math.max(maxX, minX + CELL)),
		minZ = snapDown(minZ),
		maxZ = snapUp(math.max(maxZ, minZ + CELL)),
	},
		sumY / n
end

-- Interpolated ground height along an edge; coord runs along x for N/S and along z for W/E.
local function edgeHeight(edge, coord)
	local f = clamp((coord - edge.start) / EDGE_STEP, 0, #edge.values - 1)
	local i = math.floor(f)
	local a = edge.values[i + 1]
	local b = edge.values[math.min(i + 2, #edge.values)]
	return a + (b - a) * (f - i)
end

-- Min/max of the edge samples covering the coordinate range [a, b].
local function edgeRange(edge, a, b)
	local last = #edge.values
	local i = clamp(math.floor((a - edge.start) / EDGE_STEP), 0, last - 1)
	local j = clamp(math.ceil((b - edge.start) / EDGE_STEP), 0, last - 1)
	local lo, hi = math.huge, -math.huge
	for k = math.min(i, j), math.max(i, j) do
		lo, hi = math.min(lo, edge.values[k + 1]), math.max(hi, edge.values[k + 1])
	end
	return lo, hi
end

-- Mountain surface above ground g at distance d from the play area. The crest distance varies between
-- 0.45 and 0.65 * breite; behind the crest the ridge falls to 60% of its height at breite.
local function mountainProfile(p, g, d, x, z)
	local dc = (0.45 + 0.2 * noise(x, z, p.seed + 5, 900)) * p.breite
	local factor
	if d <= dc then
		factor = smooth(clamp(d / dc, 0, 1))
	else
		factor = 1 - 0.4 * smooth(clamp((d - dc) / (p.breite - dc), 0, 1))
	end
	-- Ridged value noise, 3 octaves, mapped to 0.7..1.3 (v is in [0,1], so amp >= 0.7 always).
	local r1 = 1 - math.abs(noise(x, z, p.seed + 10, 360) * 2 - 1)
	local r2 = 1 - math.abs(noise(x, z, p.seed + 11, 150) * 2 - 1)
	local r3 = 1 - math.abs(noise(x, z, p.seed + 12, 64) * 2 - 1)
	local amp = 0.7 + 0.6 * (0.5 * r1 + 0.3 * r2 + 0.2 * r3)
	local small = (noise(x, z, p.seed + 1, 60) - 0.5) * 2 * 0.04 * p.berghoehe * factor
	return g + p.berghoehe * factor * amp + small
end

-- Mountain material from the (faded) height above ground and the local slope: noisy grass/rock boundary,
-- rock on steep parts, grass higher up on gentle parts, snow above a noisy snow line.
local function mountainMaterial(p, rel, slope, x, z)
	if rel < 0.06 then
		return GRASS
	end
	local n = noise(x, z, p.seed + 3, 40) - 0.5
	local snowLine = 0.85 + (noise(x, z, p.seed + 4, 55) - 0.5) * 0.2
	if rel > snowLine and slope < 1.6 then
		return SNOW
	end
	if slope > 0.9 + n * 0.3 then
		return ROCK
	end
	local grassLine = 0.22 + (slope < 0.5 and 0.18 or 0) + n * 0.25
	return rel < grassLine and GRASS or ROCK
end

-- Sea surface: beach sloping to the sea floor, optionally a rocky rim at the horizon. Returns surface, rim weight.
-- The rim always stands above a viewer on the shore: top is clamped to [floorTop, capTop].
local function seaProfile(plan, g, d, x, z)
	local p, sb, level = plan.params, plan.strand, plan.level
	local floor = level - p.meerestiefe
	local dn = math.max(0, d + (noise(x, z, p.seed + 2, 90) - 0.5) * 0.3 * sb * math.min(d / 32, 1))
	local s = g + (floor - g) * smooth(clamp(dn / sb, 0, 1))
	local rim = 0
	local rimStart = (0.75 + 0.1 * noise(x, z, p.seed + 6, 700)) * p.breite
	if p.horizontfelsen and d > rimStart then
		rim = smooth(clamp((d - rimStart) / (0.9 * (p.breite - rimStart)), 0, 1))
		local viewer = g - level + 24
		local floorTop = level + math.max(0.15 * p.berghoehe, viewer)
		local capTop = level + math.max(0.5 * p.berghoehe, viewer)
		local n2 = 0.65 * noise(x, z, p.seed + 7, 200) + 0.35 * noise(x, z, p.seed + 8, 70)
		local top = clamp(level + p.berghoehe * (0.15 + 0.35 * n2), floorTop, capTop)
		if top > s then
			s += (top - s) * rim
		end
	end
	return s, rim
end

local function seaMaterial(plan, s, rim, x, z)
	local p, level = plan.params, plan.level
	if rim > 0.1 then
		if rim > 0.6 and s - level > 0.3 * p.berghoehe and noise(x, z, p.seed + 9, 50) > 0.45 then
			return GRASS
		end
		return ROCK
	elseif s > level + 6 then
		return GRASS
	elseif s >= level - 8 then
		return SAND
	end
	return s < level - p.meerestiefe * 0.5 and ROCK or SAND
end

-- Height blend at (x, z): nil when no edge geometry applies, else {surface, ground, sea, rim, seaDominant}.
-- With a single active side next to a "Kein" side the distance is that side's own and the height offset
-- from the ground fades out towards the Kein side (no cliff at the corner square).
local function blend(plan, x, z)
	local r, p = plan.rect, plan.params
	local dx = math.max(r.minX - x, x - r.maxX, 0)
	local dz = math.max(r.minZ - z, z - r.maxZ, 0)
	local d = math.max(dx, dz)
	if d == 0 or d > p.breite then
		return nil
	end
	local sx = dx > 0 and (x < r.minX and "W" or "E") or nil
	local sz = dz > 0 and (z < r.minZ and "N" or "S") or nil
	if sx and plan.sides[sx] == "Kein" then
		sx = nil
	end
	if sz and plan.sides[sz] == "Kein" then
		sz = nil
	end
	if not sx and not sz then
		return nil
	end
	-- Corner weight of the x-side; smooth(dx/(dx+dz)) has no seam at dx = 0 or dz = 0 (0/0 guarded).
	local wx, wz = sx and 1 or 0, sz and 1 or 0
	local fade = 1
	if sx and sz then
		wx = dx + dz > 0 and smooth(dx / (dx + dz)) or 0.5
		wz = 1 - wx
	else
		local own, other = dz, dx
		if sx then
			own, other = dx, dz
		end
		d = own
		fade = 1 - smooth(clamp(other / p.breite, 0, 1))
	end
	local surface, ground, sea, rim, seaDominant, best = 0, 0, 0, 0, false, -1
	for _, item in { { sx, wx, z }, { sz, wz, x } } do
		local side, w, coord = item[1], item[2], item[3]
		if side and w > 0 then
			local g = edgeHeight(plan.edges[side], coord)
			local s, rm, isSea = 0, 0, plan.sides[side] == "Meer"
			if isSea then
				s, rm = seaProfile(plan, g, d, x, z)
				sea += w
			else
				s = mountainProfile(p, g, d, x, z)
			end
			surface += (g + (s - g) * fade) * w
			ground += g * w
			rim += rm * fade * w
			if w > best then
				best, seaDominant = w, isSea
			end
		end
	end
	return { surface = surface, ground = ground, sea = sea, rim = rim, seaDominant = seaDominant }
end

-- Terrain column at (x, z): nil when no edge geometry applies, else {surface, sea (weight 0..1), mat}.
-- The material comes from the faded surface, so flat ground never gets rock or snow.
local function column(plan, x, z)
	local b = blend(plan, x, z)
	if not b then
		return nil
	end
	local p = plan.params
	local mat
	if b.seaDominant then
		mat = seaMaterial(plan, b.surface, b.rim, x, z)
	else
		local bx, bz = blend(plan, x + 8, z), blend(plan, x, z + 8)
		local sx = bx and bx.surface or b.ground
		local sz = bz and bz.surface or b.ground
		local slope = math.max(math.abs(sx - b.surface), math.abs(sz - b.surface)) / 8
		mat = mountainMaterial(p, (b.surface - b.ground) / p.berghoehe, slope, x, z)
	end
	return { surface = b.surface, sea = b.sea, mat = mat }
end

local function addTiles(tiles, x0, z0, x1, z1, kind, sides)
	for tx = x0, x1 - 1, TILE do
		for tz = z0, z1 - 1, TILE do
			table.insert(tiles, {
				x0 = tx,
				z0 = tz,
				x1 = math.min(tx + TILE, x1),
				z1 = math.min(tz + TILE, z1),
				kind = kind,
				sides = sides,
			})
		end
	end
end

local function plan(rawParams, input, sampleHeight)
	local p = normalizeParams(rawParams)
	local rect, avgY = areaBounds(input)
	local function sample(x, z)
		local ok, h = pcall(sampleHeight, x, z)
		return ok and isFinite(h) and h or avgY
	end
	local sides = { N = p.norden, S = p.sueden, E = p.osten, W = p.westen }
	local sea = false
	for _, kind in sides do
		sea = sea or kind == "Meer"
	end

	-- Ground samples every 8 studs, 4 studs inside the rect.
	local edges = {}
	local lo, hi, seaMin = math.huge, -math.huge, math.huge
	for side in sides do
		local alongX = side == "N" or side == "S"
		local start = alongX and rect.minX or rect.minZ
		local len = (alongX and rect.maxX or rect.maxZ) - start
		local fixed = ({ N = rect.minZ + 4, S = rect.maxZ - 4, W = rect.minX + 4, E = rect.maxX - 4 })[side]
		local values = {}
		for i = 0, math.floor(len / EDGE_STEP) do
			local c = start + i * EDGE_STEP
			local h = alongX and sample(c, fixed) or sample(fixed, c)
			values[i + 1] = h
			lo, hi = math.min(lo, h), math.max(hi, h)
			if sides[side] == "Meer" then
				seaMin = math.min(seaMin, h)
			end
		end
		edges[side] = { start = start, values = values }
	end

	local level = p.meeresspiegel_fest and p.meeresspiegel or (sea and seaMin or lo) + p.wasserhoehe
	local strand = math.min(p.strandbreite, p.breite * 0.5)
	local seaFloor = level - p.meerestiefe
	local result = {
		rect = rect,
		params = p,
		sides = sides,
		edges = edges,
		level = level,
		strand = strand,
		seaFloor = seaFloor,
		tiles = {},
	}

	local b = p.breite
	local tiles = result.tiles
	if sides.N ~= "Kein" then
		addTiles(tiles, rect.minX, rect.minZ - b, rect.maxX, rect.minZ, "side", { "N" })
	end
	if sides.S ~= "Kein" then
		addTiles(tiles, rect.minX, rect.maxZ, rect.maxX, rect.maxZ + b, "side", { "S" })
	end
	if sides.W ~= "Kein" then
		addTiles(tiles, rect.minX - b, rect.minZ, rect.minX, rect.maxZ, "side", { "W" })
	end
	if sides.E ~= "Kein" then
		addTiles(tiles, rect.maxX, rect.minZ, rect.maxX + b, rect.maxZ, "side", { "E" })
	end
	for _, c in { { "N", "W", -1, -1 }, { "N", "E", 1, -1 }, { "S", "W", -1, 1 }, { "S", "E", 1, 1 } } do
		if sides[c[1]] ~= "Kein" or sides[c[2]] ~= "Kein" then
			local x0 = c[3] < 0 and rect.minX - b or rect.maxX
			local z0 = c[4] < 0 and rect.minZ - b or rect.maxZ
			addTiles(tiles, x0, z0, x0 + b, z0 + b, "corner", { c[1], c[2] })
		end
	end

	-- Per-tile vertical range from the boundary samples under the tile and, for sea tiles, the ground inside.
	local voxels = 0
	for index, tile in tiles do
		local tLo, tHi, seaTile, sideTop = math.huge, -math.huge, false, -math.huge
		for _, side in tile.sides do
			if sides[side] ~= "Kein" then
				local alongX = side == "N" or side == "S"
				local a, c = tile.z0, tile.z1
				if alongX then
					a, c = tile.x0, tile.x1
				end
				local sLo, sHi = edgeRange(edges[side], a, c)
				tLo, tHi = math.min(tLo, sLo), math.max(tHi, sHi)
				if sides[side] == "Meer" then
					seaTile = true
					-- capTop of the sea rim (see seaProfile).
					sideTop = math.max(sideTop, level + math.max(0.5 * p.berghoehe, sHi - level + 24))
				else
					sideTop = math.max(sideTop, sHi + MOUNTAIN_TOP * p.berghoehe)
				end
			end
		end
		if seaTile then
			for x = tile.x0, tile.x1, 32 do
				for z = tile.z0, tile.z1, 32 do
					local h = sample(x, z)
					tLo, tHi = math.min(tLo, h), math.max(tHi, h)
				end
			end
			tLo = math.min(tLo, seaFloor, level)
		end
		local top = math.max(tHi + p.berghoehe, sideTop)
		if seaTile then
			top = math.max(top, level)
		end
		tile.yMin = snapDown(tLo) - 64
		tile.yMax = snapUp(top + 32)
		assert(
			tile.yMax - tile.yMin <= MAX_TILE_HEIGHT,
			`mapedge: Kachel {index} ist hoeher als {MAX_TILE_HEIGHT} Studs`
		)
		tile.cells = ((tile.x1 - tile.x0) / CELL)
			* ((tile.z1 - tile.z0) / CELL)
			* ((tile.yMax - tile.yMin) / CELL)
		voxels += tile.cells
	end
	assert(voxels <= MAX_VOXELS, `mapedge: zu viele Voxel ({voxels}), Maximum {MAX_VOXELS}`)
	result.stats =
		{ tiles = #tiles, voxels = voxels, estimatedBackupMB = voxels * BACKUP_BYTES_PER_VOXEL / 1e6 }

	-- Invisible closed wall rectangle (plain data), standing just in front of the mountain crest or beach.
	result.walls = {}
	if p.barriere then
		local off = {}
		for side, kind in sides do
			off[side] = kind == "Gebirge" and 0.3 * b
				or kind == "Meer" and math.min(strand + 96, b * 0.6)
				or 0
		end
		local gLo, gHi = lo, hi
		if sea then
			gLo, gHi = math.min(gLo, seaFloor), math.max(gHi, level)
		end
		local y0 = snapDown(gLo) - 64
		local y1 = math.min(snapUp(gHi + MOUNTAIN_TOP * p.berghoehe + 32) + 512, y0 + WALL_MAX_HEIGHT)
		local wx0, wx1 = rect.minX - off.W, rect.maxX + off.E
		local wz0, wz1 = rect.minZ - off.N, rect.maxZ + off.S
		local function run(side, fixed, a0, a1, alongX)
			for s = a0, a1 - 1, WALL_SEGMENT do
				local e = math.min(s + WALL_SEGMENT, a1)
				table.insert(result.walls, {
					side = side,
					cx = alongX and (s + e) / 2 or fixed,
					cz = alongX and fixed or (s + e) / 2,
					cy = (y0 + y1) / 2,
					sx = alongX and e - s or WALL_THICKNESS,
					sy = y1 - y0,
					sz = alongX and WALL_THICKNESS or e - s,
				})
			end
		end
		run("N", wz0, wx0, wx1, true)
		run("S", wz1, wx0, wx1, true)
		run("W", wx0, wz0, wz1, false)
		run("E", wx1, wz0, wz1, false)
		result.wallBounds = { minX = wx0, maxX = wx1, minZ = wz0, maxZ = wz1 }
	end
	return result
end

-- Roblox datatypes come from the services table (fakes in tests) or the engine globals.
local function datatypes(services)
	return {
		Instance = services.Instance or Instance,
		Vector3 = services.Vector3 or Vector3,
		Vector3int16 = services.Vector3int16 or Vector3int16,
		Region3 = services.Region3 or Region3,
		Region3int16 = services.Region3int16 or Region3int16,
	}
end

local function pause()
	if task then
		task.wait()
	end
end

local function child(parent, name, create)
	local found = parent:FindFirstChild(name)
	if not found and create then
		found = create()
		found.Name = name
		found.Parent = parent
	end
	return found
end

-- Pastes every saved tile back; the backup folder is destroyed only after all pastes succeeded.
local function restore(services)
	local root = services.ServerStorage:FindFirstChild("EldoriaToolsBackups")
	local folder = root and root:FindFirstChild("mapedge")
	if not folder then
		return false
	end
	local V3i = datatypes(services).Vector3int16
	local list = folder:GetChildren()
	table.sort(list, function(a, b)
		return (tonumber(a.Name) or 0) < (tonumber(b.Name) or 0)
	end)
	for _, region in list do
		local corner = region:GetAttribute("Corner")
		services.Terrain:PasteRegion(region, V3i.new(corner.X, corner.Y, corner.Z), true)
		pause()
	end
	folder:Destroy()
	if #root:GetChildren() == 0 then
		root:Destroy()
	end
	return true
end

local function apply(thePlan, services)
	local Terrain, Workspace, Storage = services.Terrain, services.Workspace, services.ServerStorage
	local types = datatypes(services)
	local newInstance, V3, V3i, R3i, R3 =
		types.Instance.new, types.Vector3, types.Vector3int16, types.Region3int16, types.Region3
	local tools = Workspace:FindFirstChild("EldoriaTools")
	local oldBackups = Storage:FindFirstChild("EldoriaToolsBackups")
	if
		(tools and tools:FindFirstChild("mapedge")) or (oldBackups and oldBackups:FindFirstChild("mapedge"))
	then
		error(
			"mapedge: erst entfernen (Workspace.EldoriaTools/mapedge oder ServerStorage-Backup existiert bereits)"
		)
	end
	local function folderFactory()
		return newInstance("Folder")
	end
	local wallFolder = child(child(Workspace, "EldoriaTools", folderFactory), "mapedge", folderFactory)
	local backupFolder = child(child(Storage, "EldoriaToolsBackups", folderFactory), "mapedge", folderFactory)

	local ok, err = pcall(function()
		for index, tile in thePlan.tiles do
			local cx, cy, cz = tile.x0 // CELL, tile.yMin // CELL, tile.z0 // CELL
			local nx, ny, nz =
				(tile.x1 - tile.x0) // CELL, (tile.yMax - tile.yMin) // CELL, (tile.z1 - tile.z0) // CELL
			local backup = Terrain:CopyRegion(
				R3i.new(V3i.new(cx, cy, cz), V3i.new(cx + nx - 1, cy + ny - 1, cz + nz - 1))
			)
			local size = backup.SizeInCells
			assert(
				size.X == nx and size.Y == ny and size.Z == nz,
				`mapedge: Backup-Groesse stimmt nicht fuer Kachel {index}`
			)
			backup.Name = tostring(index)
			backup:SetAttribute("Corner", V3.new(cx, cy, cz))
			backup.Parent = backupFolder

			local region = R3.new(V3.new(tile.x0, tile.yMin, tile.z0), V3.new(tile.x1, tile.yMax, tile.z1))
			local data = Terrain:ReadVoxelChannels(
				region,
				CELL,
				{ "SolidMaterialIndex", "SolidOccupancy", "LiquidOccupancy" }
			)
			local mats, solid, liquid = data.SolidMaterialIndex, data.SolidOccupancy, data.LiquidOccupancy
			local level = thePlan.level
			for i = 1, nx do
				for k = 1, nz do
					local col = column(
						thePlan,
						tile.x0 + (i - 1) * CELL + CELL / 2,
						tile.z0 + (k - 1) * CELL + CELL / 2
					)
					if col then
						local carve = col.sea > 0
						for j = 1, ny do
							local bottom = tile.yMin + (j - 1) * CELL
							local occ = clamp((col.surface - bottom) / CELL, 0, 1)
							local mat = bottom >= col.surface - SURFACE_LAYER and col.mat or ROCK
							if carve then
								-- Sea column: overwrite, water fills the free part up to the level.
								solid[i][j][k] = occ
								if occ > 0 then
									mats[i][j][k] = mat
								end
								liquid[i][j][k] = occ < 1 and clamp((level - bottom) / CELL, 0, 1) or 0
							elseif occ > solid[i][j][k] then
								-- Mountain column: merge, never erase existing terrain.
								solid[i][j][k] = occ
								mats[i][j][k] = mat
							end
						end
					end
				end
			end
			-- Studio's read result carries an extra Size key that Write rejects: pass only the three channels.
			Terrain:WriteVoxelChannels(
				region,
				CELL,
				{ SolidMaterialIndex = mats, SolidOccupancy = solid, LiquidOccupancy = liquid }
			)
			pause()
		end
		for _, w in thePlan.walls do
			local part = newInstance("Part")
			part.Name = "Wall_" .. w.side
			part.Anchored = true
			part.CanCollide = true
			part.CanTouch = false
			part.Transparency = 1
			part.CastShadow = false
			part.Size = V3.new(w.sx, w.sy, w.sz)
			part.Position = V3.new(w.cx, w.cy, w.cz)
			part.Parent = wallFolder
		end
	end)
	if not ok then
		wallFolder:Destroy()
		local restored, restoreErr = pcall(restore, services)
		if not restored then
			error(
				`{tostring(err)} (Wiederherstellung fehlgeschlagen, Backup bleibt erhalten: {tostring(
					restoreErr
				)})`,
				0
			)
		end
		error(err, 0)
	end
	return { folder = wallFolder, tiles = #thePlan.tiles }
end

-- Restores terrain from ServerStorage backups; record may be nil or empty.
local function remove(_record, services)
	local tools = services.Workspace:FindFirstChild("EldoriaTools")
	local folder = tools and tools:FindFirstChild("mapedge")
	restore(services)
	if folder then
		folder:Destroy()
	end
end

return {
	id = "mapedge",
	title = "Kartenrand (Gebirge / Meer)",
	inputs = "area",
	params = PARAMS,
	plan = plan,
	column = column,
	apply = apply,
	remove = remove,
}
