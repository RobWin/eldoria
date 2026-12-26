--[[
	Eldoria - writes the packed terrain of the compact map into Terrain without the Terrain Editor window (Studio tool, NOT
	shipped). Edit mode only. Nothing happens at require time. It never calls Terrain:Clear() and never saves or publishes.

	  local T = require(game.ServerStorage._VR_Tools.TerrainImport)
	  T.probe(opts?)    -> { ok, mode, maxVoxels, mixed, countCells, sizes }   which write call works and how large a region
	                       may be. Writes a few cells high above the map (y 4096) and removes them again.
	                       opts.deep = true also tries 2 and 4 million voxels (slow, needs memory)
	  T.trial(quadrant, offsetX, offsetZ)  "00" (north-west), "01", "10", "11". Writes that quadrant moved by the offset
	                       (snapped to 4 studs), only outside the current map (+-8000) and only if the whole box is empty.
	                       -> { ok, sizeBefore, sizeAfter, terrainMB, measuredBy, box, voxels, ... }
	  T.eraseTrial()    -> { ok, verifiedBy }   clears the whole box of the trial (y -100 to the top), also after an abort,
	                       and checks that it is empty
	  T.replace(quadrant)  DESTRUCTIVE: clears the box of the quadrant at its real place (y -256 to 1600), then writes it.
	                       There is no way back except the version history of the place. Terrain beyond the new map
	                       (+-6656) is not touched.
	  T.resume()        -> continues whatever was interrupted (error, stop, closed Studio) at the next chunk
	  T.stop()          -> the running call ends after its current chunk
	  T.status()        -> { ok, active, kind, phase, next, chunks }
	RESULT  { ok = true, ... } or { ok = false, error = text }. The calls yield until they are done; run them in
	task.spawn and poll T.status() if the caller has a time limit.

	DATA    ServerStorage.VR_TerrainData, written by tools/design/terrain_pack.py. Remove it before the place is saved, it is
	        only needed for the import. The modules are cloned before require: a new sync counts at once.
	STATE   ServerStorage.VR_TerrainJob (attributes) while something is unfinished or a trial stands.
	SHAPE   Per 4-stud column: height bilinear between the pixels, material of the nearest pixel, the top cell partly
	        filled. A chunk of 32 x 32 columns gets a band from below its lowest to above its highest surface (including the
	        neighbour columns), everything in it is solid up to the surface; below the band one uniform block of Rock down
	        to y -100. Water fills columns below y = 0 up to 0, their bed is Sand or Mud. Lava is solid CrackedLava: the
	        lava pixels plus the lines and the crater of world.json at voxel resolution; no water on it.
	SIZE    From size() of _VR_Tools.Ambience (called without terrainMB it serializes workspace.Terrain), else of
	        _VR_Tools.Villages, which always does.
	Lune test: tests/studio-tools/terrain_import.test.luau
]]

local T = {}

local ServerStorage = game:GetService("ServerStorage")
local DATA, JOB, TOOLS = "VR_TerrainData", "VR_TerrainJob", "_VR_Tools"
local CELL = 4
local CHUNK = 32 -- columns per side of one write
local MAP_HALF = 8000 -- current (old, larger) map; a trial has to stay outside
local BASE_Y = -100
local CLEAR_LOW, CLEAR_HIGH = -256, 1600 -- replace(): the old map reaches from -100 to 1400
local PROBE_Y = 4096
local MARGIN = 2 -- cells of the band below the lowest surface
local AIR, WATER, ROCK = Enum.Material.Air, Enum.Material.Water, Enum.Material.Rock
local LAVA = Enum.Material.CrackedLava

local limits: any = nil -- result of the last successful probe
local runner: thread? = nil
local stopping = false
local lastWait, lastPrint = os.clock(), 0

local function fail(text)
	return { ok = false, error = text }
end

local function breathe()
	if os.clock() - lastWait > 0.1 then
		task.wait()
		lastWait = os.clock()
	end
end

local function active(): boolean
	return runner ~= nil and runner ~= coroutine.running() and coroutine.status(runner) ~= "dead"
end

local function guard()
	if game:GetService("RunService"):IsRunning() then
		return "run this in Edit mode, not during a playtest"
	elseif active() then
		return "a call is still running: T.status(), T.stop()"
	end
	return nil
end

-- Runs fn as the one active call; an error becomes a result.
local function exclusive(fn)
	local problem = guard()
	if problem then
		return fail(problem)
	end
	runner, stopping, lastWait = coroutine.running(), false, os.clock()
	local ok, result = pcall(fn)
	runner = nil
	return if ok then result else fail(tostring(result))
end

-- ---------------------------------------------------------------------------------------------- packed data

local function decodeBase64(text: string, out: buffer, at: number): number
	local code = table.create(256, 0)
	local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	for i = 1, 64 do
		code[string.byte(alphabet, i) + 1] = i - 1
	end
	local source, length = buffer.fromstring(text), #text
	assert(length % 4 == 0, "base64 length")
	local pad = if string.sub(text, -2) == "==" then 2 elseif string.sub(text, -1) == "=" then 1 else 0
	for i = 0, length - 4, 4 do
		local bits = code[buffer.readu8(source, i) + 1] * 262144
			+ code[buffer.readu8(source, i + 1) + 1] * 4096
			+ code[buffer.readu8(source, i + 2) + 1] * 64
			+ code[buffer.readu8(source, i + 3) + 1]
		local count = if i == length - 4 then 3 - pad else 3
		buffer.writeu8(out, at, bits // 65536)
		if count > 1 then
			buffer.writeu8(out, at + 1, bits // 256 % 256)
		end
		if count > 2 then
			buffer.writeu8(out, at + 2, bits % 256)
		end
		at += count
	end
	return at
end

local function adler32(data: buffer): number
	local a, b, length = 1, 0, buffer.len(data)
	for from = 0, length - 1, 4096 do
		for i = from, math.min(from + 4096, length) - 1 do
			a += buffer.readu8(data, i)
			b += a
		end
		a %= 65521
		b %= 65521
	end
	return b * 65536 + a
end

local function fresh(folder, name)
	local module = folder:FindFirstChild(name)
	assert(module, DATA .. "." .. name .. " is missing: run terrain_pack.py and sync again")
	return (require :: any)(module:Clone())
end

local function loadData(quadrant)
	local folder = ServerStorage:FindFirstChild(DATA)
	assert(folder, "ServerStorage." .. DATA .. " is missing")
	local manifest = fresh(folder, "Manifest")
	assert(manifest.version == 1, "unknown version of the packed data")
	local meta = manifest.quadrants[quadrant]
	assert(meta, 'quadrant must be "00", "01", "10" or "11"')
	local pixels = manifest.pixels
	assert(meta.bytes == pixels * pixels * 3, "size of the packed data")
	local bytes, at = buffer.create(meta.bytes), 0
	for i = 1, meta.chunks do
		at = decodeBase64(fresh(folder, string.format("T%s_%02d", quadrant, i)), bytes, at)
		breathe()
	end
	assert(
		at == meta.bytes and adler32(bytes) == meta.adler,
		"packed data is incomplete or mixed: sync again"
	)
	local materials = {}
	for i, name in manifest.materials do
		materials[i - 1] = (Enum.Material :: any)[name]
	end
	local D = {
		quadrant = quadrant,
		build = manifest.build,
		n = pixels,
		step = manifest.step,
		minX = meta.minX,
		minZ = meta.minZ,
		yMin = manifest.yMin,
		scale = (manifest.yMax - manifest.yMin) / 65535,
		top = math.ceil(manifest.yMax / CELL) * CELL,
		cells = (pixels - 1) * manifest.step // CELL,
		bytes = bytes,
		materials = materials,
		lava = manifest.lava,
	}
	assert(D.yMin == BASE_Y, "lower edge of the packed data")
	return D
end

local function pixelHeight(D, c, r): number
	return D.yMin + buffer.readu16(D.bytes, (r * D.n + c) * 2) * D.scale
end

local function pixelMaterial(D, c, r)
	return D.materials[buffer.readu8(D.bytes, D.n * D.n * 2 + r * D.n + c)]
end

-- Column i, k (from 0) of the quadrant -> pixel coordinates of its middle.
local function pixelOf(D, i)
	return (i + 0.5) * CELL / D.step
end

-- Bilinear. One column beyond the edge is continued from the last two pixels.
local function columnHeight(D, i, k): number
	local px, pz = pixelOf(D, i), pixelOf(D, k)
	local c, r = math.clamp(math.floor(px), 0, D.n - 2), math.clamp(math.floor(pz), 0, D.n - 2)
	local tx, tz = px - c, pz - r
	local north = pixelHeight(D, c, r) * (1 - tx) + pixelHeight(D, c + 1, r) * tx
	local south = pixelHeight(D, c, r + 1) * (1 - tx) + pixelHeight(D, c + 1, r + 1) * tx
	return math.max(north * (1 - tz) + south * tz, BASE_Y)
end

local function columnMaterial(D, i, k, height: number)
	local px, pz = pixelOf(D, i), pixelOf(D, k)
	local material = pixelMaterial(D, math.floor(px + 0.5), math.floor(pz + 0.5))
	if height >= 0 or material == LAVA or material == Enum.Material.Sand or material == Enum.Material.Mud then
		return material
	end
	-- Under water next to a dry pixel: the bed of the lowest pixel around.
	local low, bed = math.huge, Enum.Material.Mud
	for c = math.floor(px), math.floor(px) + 1 do
		for r = math.floor(pz), math.floor(pz) + 1 do
			local found, y = pixelMaterial(D, c, r), pixelHeight(D, c, r)
			if y < low and (found == Enum.Material.Sand or found == Enum.Material.Mud) then
				low, bed = y, found
			end
		end
	end
	return bed
end

-- Lava shapes near a chunk: function(x, z) -> boolean in map coordinates, or nil.
local function lavaNear(D, x0, z0, x1, z1)
	local lines, discs = {}, {}
	for _, item in D.lava do
		if item.radius then
			if
				item.x + item.radius > x0
				and item.x - item.radius < x1
				and item.z + item.radius > z0
				and item.z - item.radius < z1
			then
				table.insert(discs, item)
			end
		else
			local p, half = item.points, item.width / 2
			for i = 1, #p - 3, 2 do
				if
					math.max(p[i], p[i + 2]) + half > x0
					and math.min(p[i], p[i + 2]) - half < x1
					and math.max(p[i + 1], p[i + 3]) + half > z0
					and math.min(p[i + 1], p[i + 3]) - half < z1
				then
					table.insert(lines, { p[i], p[i + 1], p[i + 2] - p[i], p[i + 3] - p[i + 1], half * half })
				end
			end
		end
	end
	if #lines == 0 and #discs == 0 then
		return nil
	end
	return function(x, z)
		for _, disc in discs do
			if (x - disc.x) ^ 2 + (z - disc.z) ^ 2 <= disc.radius ^ 2 then
				return true
			end
		end
		for _, s in lines do
			local dx, dz, long = x - s[1], z - s[2], s[3] * s[3] + s[4] * s[4]
			local t = if long > 0 then math.clamp((dx * s[3] + dz * s[4]) / long, 0, 1) else 0
			if (dx - t * s[3]) ^ 2 + (dz - t * s[4]) ^ 2 <= s[5] then
				return true
			end
		end
		return false
	end
end

-- Surface of the chunk that starts at column i0, k0: heights with one neighbour ring, and the band in cells (y0 to y1 - 1).
local function chunkPlan(D, i0, k0, nx, nz)
	local heights, low, high = {}, math.huge, -math.huge
	for i = 0, nx + 1 do
		local line = table.create(nz + 2)
		for k = 0, nz + 1 do
			local y = columnHeight(D, i0 + i - 1, k0 + k - 1)
			line[k + 1] = y
			low, high = math.min(low, y), math.max(high, y)
		end
		heights[i + 1] = line
	end
	return {
		i0 = i0,
		k0 = k0,
		nx = nx,
		nz = nz,
		heights = heights,
		y0 = math.max(math.floor(low / CELL) - MARGIN, BASE_Y // CELL),
		y1 = math.min(
			math.max(math.ceil(high / CELL), if low < 0 then 0 else -math.huge, BASE_Y // CELL + 1),
			D.top // CELL
		),
	}
end

-- Cells y0 to y1 - 1 of the chunk as [x][y][z] arrays: material, solid occupancy, liquid occupancy.
local function chunkVoxels(D, plan, y0, y1)
	local x0, z0 = D.minX + plan.i0 * CELL, D.minZ + plan.k0 * CELL
	local inLava = lavaNear(D, x0, z0, x0 + plan.nx * CELL, z0 + plan.nz * CELL)
	local materials, solids, liquids, ny = {}, {}, {}, y1 - y0
	for i = 1, plan.nx do
		local mx, sx, lx = table.create(ny), table.create(ny), table.create(ny)
		for j = 1, ny do
			mx[j], sx[j], lx[j] =
				table.create(plan.nz, AIR), table.create(plan.nz, 0), table.create(plan.nz, 0)
		end
		local H = plan.heights
		for k = 1, plan.nz do
			local y = H[i + 1][k + 1]
			local material = columnMaterial(D, plan.i0 + i - 1, plan.k0 + k - 1, y)
			if inLava and inLava(x0 + (i - 0.5) * CELL, z0 + (k - 0.5) * CELL) then
				material = LAVA
			end
			local wet = y < 0 and material ~= LAVA
			-- The surface material goes down as far as a lower neighbour leaves the side open, and one cell more.
			local skin = math.min(y, H[i][k + 1], H[i + 2][k + 1], H[i + 1][k], H[i + 1][k + 2]) - CELL
			for j = 1, ny do
				local bottom = (y0 + j - 1) * CELL
				local solid = math.clamp((y - bottom) / CELL, 0, 1)
				if solid >= 1 / 256 then
					mx[j][k] = if bottom + CELL > skin then material else ROCK
					sx[j][k] = solid
				end
				if solid < 1 then
					if not wet or bottom >= 0 then
						if solid == 0 then
							break
						end
					else
						lx[j][k] = 1
					end
				end
			end
		end
		materials[i], solids[i], liquids[i] = mx, sx, lx
	end
	return materials, solids, liquids
end

-- ---------------------------------------------------------------------------------------------- Terrain calls

local function regionOf(x, y, z, nx, ny, nz)
	return Region3.new(Vector3.new(x, y, z), Vector3.new(x + nx * CELL, y + ny * CELL, z + nz * CELL))
end

local function writeCells(mode, region, materials, solids, liquids)
	if mode == "WriteVoxelChannels" then
		workspace.Terrain:WriteVoxelChannels(
			region,
			CELL,
			{ SolidMaterial = materials, SolidOccupancy = solids, LiquidOccupancy = liquids }
		)
		return
	end
	-- One material per cell: a cell that is mostly water becomes water.
	for i, plane in liquids do
		for j, row in plane do
			for k, liquid in row do
				if liquid > 0 and solids[i][j][k] < 0.5 then
					materials[i][j][k], solids[i][j][k] = WATER, 1
				end
			end
		end
	end
	workspace.Terrain:WriteVoxels(region, CELL, materials, solids)
end

-- -> materials, solid occupancy, liquid occupancy (nil with WriteVoxels: water is a material there)
local function readCells(mode, region)
	if mode == "WriteVoxelChannels" then
		local data = workspace.Terrain:ReadVoxelChannels(
			region,
			CELL,
			{ "SolidMaterial", "SolidOccupancy", "LiquidOccupancy" }
		)
		return data.SolidMaterial, data.SolidOccupancy, data.LiquidOccupancy
	end
	local materials, solids = workspace.Terrain:ReadVoxels(region, CELL)
	return materials, solids, nil
end

local function anyFilled(cells): boolean
	for _, plane in ipairs(cells) do
		for _, row in ipairs(plane) do
			for _, value in ipairs(row) do
				if value > 0 then
					return true
				end
			end
		end
	end
	return false
end

local function regionEmpty(mode, region): boolean
	if mode == "WriteVoxelChannels" then
		local data =
			workspace.Terrain:ReadVoxelChannels(region, CELL, { "SolidOccupancy", "LiquidOccupancy" })
		return not anyFilled(data.SolidOccupancy) and not anyFilled(data.LiquidOccupancy)
	end
	local _, solids = workspace.Terrain:ReadVoxels(region, CELL)
	return not anyFilled(solids)
end

local function fillBox(x, z, nx, nz, low, high, material)
	-- Same size limit as for the writes; FillBlock documents none.
	local tall = if limits then math.max(1, limits.maxVoxels // (nx * nz)) * CELL else high - low
	while low < high do
		local top = math.min(low + tall, high)
		workspace.Terrain:FillBlock(
			CFrame.new(x + nx * CELL / 2, (low + top) / 2, z + nz * CELL / 2),
			Vector3.new(nx * CELL, top - low, nz * CELL),
			material
		)
		low = top
	end
end

local function countCells(): number?
	local ok, count = pcall(function()
		return workspace.Terrain:CountCells()
	end)
	return if ok then count else nil
end

local function solidArrays(nx, ny, nz, material, solid)
	local a, b, c = {}, {}, {}
	for i = 1, nx do
		a[i], b[i], c[i] = {}, {}, {}
		for j = 1, ny do
			a[i][j], b[i][j], c[i][j] =
				table.create(nz, material), table.create(nz, solid), table.create(nz, 0)
		end
	end
	return a, b, c
end

local function probe(opts)
	opts = opts or {}
	local out = { ok = true, sizes = {}, maxVoxels = 0, problems = {} } :: any
	local spot = regionOf(0, PROBE_Y, 0, 4, 4, 4)
	for _, mode in { "WriteVoxelChannels", "WriteVoxels" } do
		local dirty = false
		local ok, problem = pcall(function()
			assert(regionEmpty(mode, spot), "the probe place at y " .. PROBE_Y .. " is not empty")
			local materials, solids, liquids = solidArrays(4, 4, 4, AIR, 0)
			materials[1][1][1], solids[1][1][1] = LAVA, 0.5
			materials[3][1][3], solids[3][1][3], liquids[3][1][3] = Enum.Material.Sand, 0.5, 1
			liquids[3][2][3] = 1
			dirty = true
			writeCells(mode, spot, materials, solids, liquids)
			local m, s, l = readCells(mode, spot)
			assert(m[1][1][1] == LAVA and math.abs(s[1][1][1] - 0.5) < 0.02, "lava cell was not read back")
			assert(if l then l[3][2][3] > 0.9 else m[3][2][3] == WATER, "water cell was not read back")
			assert(m[3][1][3] == Enum.Material.Sand, "bed cell was not read back")
			out.mixed = l ~= nil and l[3][1][3] > 0.4 and math.abs(s[3][1][3] - 0.5) < 0.02
			fillBox(0, 0, 4, 4, PROBE_Y, PROBE_Y + 16, ROCK)
			m, s = readCells(mode, spot)
			assert(
				m[4][4][4] == ROCK and s[4][4][4] == 1 and s[1][1][1] == 1,
				"FillBlock does not fill exactly"
			)
			fillBox(0, 0, 4, 4, PROBE_Y, PROBE_Y + 16, AIR)
			assert(regionEmpty(mode, spot), "FillBlock with Air does not clear")
			dirty = false
		end)
		if ok then
			out.mode = mode
			break
		end
		if dirty then
			pcall(fillBox, 0, 0, 4, 4, PROBE_Y, PROBE_Y + 16, AIR)
		end
		table.insert(out.problems, mode .. ": " .. tostring(problem))
	end
	if out.mode == nil then
		return fail("no write call works: " .. table.concat(out.problems, "; "))
	end
	local sizes = { { 32, 64, 32 }, { 64, 64, 64 }, { 64, 128, 64 }, { 128, 64, 128 } }
	if opts.deep then
		table.insert(sizes, { 128, 128, 128 })
		table.insert(sizes, { 160, 160, 160 })
	end
	for _, size in sizes do
		local region = regionOf(0, PROBE_Y, 0, size[1], size[2], size[3])
		local ok, problem = pcall(function()
			assert(regionEmpty(out.mode, region), "the probe place is not empty")
			-- Air on an empty place: changes nothing.
			writeCells(out.mode, region, solidArrays(size[1], size[2], size[3], AIR, 0))
		end)
		table.insert(out.sizes, {
			voxels = size[1] * size[2] * size[3],
			ok = ok,
			error = if ok then nil else tostring(problem),
		})
		if not ok then
			break
		end
		out.maxVoxels = size[1] * size[2] * size[3]
		task.wait()
	end
	if out.maxVoxels == 0 then
		return fail("not even 65536 voxels can be written at once: " .. tostring(out.sizes[1].error))
	end
	out.countCells = countCells()
	limits = out
	return out
end

-- ---------------------------------------------------------------------------------------------- size of the place

local function measure()
	local tools = ServerStorage:FindFirstChild(TOOLS)
	for _, name in { "Ambience", "Villages" } do
		local module = tools and tools:FindFirstChild(name)
		if module then
			local result = (require :: any)(module).size()
			assert(result.ok, tostring(result.error))
			assert(type(result.terrain) == "number", name .. ".size() does not count the terrain")
			return { total = result.total, terrain = result.terrain, by = name .. ".size" }
		end
	end
	error("no size function: mount vr_ambience.luau as ServerStorage._VR_Tools.Ambience", 0)
end

-- ---------------------------------------------------------------------------------------------- jobs

local function jobOf()
	return ServerStorage:FindFirstChild(JOB)
end

local function newJob(kind, D, offsetX, offsetZ, low, high, phase, before)
	local job = Instance.new("Configuration")
	job.Name = JOB
	for key, value in
		{
			Kind = kind,
			Quadrant = D.quadrant,
			Build = D.build,
			OffsetX = offsetX,
			OffsetZ = offsetZ,
			X = D.minX + offsetX,
			Z = D.minZ + offsetZ,
			Low = low,
			High = high,
			Cells = D.cells,
			Phase = phase,
			Next = 1,
			Voxels = 0,
			SizeBefore = before.total,
			TerrainBefore = before.terrain,
			MeasuredBy = before.by,
			CellsBefore = countCells() or -1,
		}
	do
		job:SetAttribute(key, value)
	end
	job.Parent = ServerStorage
	return job
end

-- First column and size of chunk number index.
local function chunkAt(cells, index)
	local side = math.ceil(cells / CHUNK)
	local a, b = (index - 1) // side * CHUNK, (index - 1) % side * CHUNK
	return a, b, math.min(CHUNK, cells - a), math.min(CHUNK, cells - b)
end

local function slabs(nx, nz, y0, y1, fn)
	local tall = math.max(1, limits.maxVoxels // (nx * nz))
	for from = y0, y1 - 1, tall do
		fn(from, math.min(from + tall, y1))
	end
end

local STEP = {}

function STEP.scan(job, index)
	local a, b, nx, nz = chunkAt(job:GetAttribute("Cells"), index)
	local x, z = job:GetAttribute("X") + a * CELL, job:GetAttribute("Z") + b * CELL
	slabs(nx, nz, job:GetAttribute("Low") // CELL, job:GetAttribute("High") // CELL, function(from, to)
		if not regionEmpty(limits.mode, regionOf(x, from * CELL, z, nx, to - from, nz)) then
			error(string.format("NOT EMPTY: terrain near x %d, y %d, z %d", x, from * CELL, z), 0)
		end
	end)
end
STEP.verify = STEP.scan

function STEP.clear(job, index)
	local a, b, nx, nz = chunkAt(job:GetAttribute("Cells"), index)
	local x, z = job:GetAttribute("X") + a * CELL, job:GetAttribute("Z") + b * CELL
	fillBox(x, z, nx, nz, job:GetAttribute("Low"), job:GetAttribute("High"), AIR)
end
STEP.erase = STEP.clear

function STEP.write(job, index, D)
	local a, b, nx, nz = chunkAt(D.cells, index)
	local x, z = job:GetAttribute("X") + a * CELL, job:GetAttribute("Z") + b * CELL
	local plan = chunkPlan(D, a, b, nx, nz)
	fillBox(x, z, nx, nz, BASE_Y, plan.y0 * CELL, ROCK)
	slabs(nx, nz, plan.y0, plan.y1, function(from, to)
		local materials, solids, liquids = chunkVoxels(D, plan, from, to)
		local region = regionOf(x, from * CELL, z, nx, to - from, nz)
		local want, wantSolid = materials[1][1][1], solids[1][1][1]
		writeCells(limits.mode, region, materials, solids, liquids)
		if index == 1 then
			-- One look at the real place: far away the engine might drop cells without an error.
			local m, s = readCells(limits.mode, regionOf(x, from * CELL, z, 1, 1, 1))
			assert(
				math.abs(s[1][1][1] - wantSolid) < 0.02 and (wantSolid == 0 or m[1][1][1] == want),
				"the first chunk was not read back as written"
			)
		end
	end)
	job:SetAttribute("Voxels", job:GetAttribute("Voxels") + nx * nz * (plan.y1 - plan.y0))
end

-- Runs the phases from the stored position; every finished chunk is recorded.
local function run(job, phases, D)
	local count = math.ceil(job:GetAttribute("Cells") / CHUNK) ^ 2
	local at = table.find(phases, job:GetAttribute("Phase"))
	assert(at, "the job is in phase " .. tostring(job:GetAttribute("Phase")))
	for p = at, #phases do
		local phase = phases[p]
		if p > at then
			job:SetAttribute("Next", 1)
			job:SetAttribute("Phase", phase)
		end
		for index = job:GetAttribute("Next"), count do
			if stopping then
				error("stopped", 0)
			end
			STEP[phase](job, index, D)
			job:SetAttribute("Next", index + 1)
			if os.clock() - lastPrint > 5 then
				lastPrint = os.clock()
				print(
					string.format(
						"[TerrainImport] %s %s: %d of %d chunks",
						job:GetAttribute("Kind"),
						phase,
						index,
						count
					)
				)
			end
			breathe()
		end
	end
end

local function boxOf(job)
	local x, z, side = job:GetAttribute("X"), job:GetAttribute("Z"), job:GetAttribute("Cells") * CELL
	return { x, job:GetAttribute("Low"), z, x + side, job:GetAttribute("High"), z + side }
end

local PHASES = { trial = { "scan", "write" }, replace = { "clear", "write" } }

local function work(job, D)
	local kind = job:GetAttribute("Kind")
	local started = os.clock()
	local ok, problem = pcall(run, job, PHASES[kind], D)
	if not ok then
		if job:GetAttribute("Phase") == "scan" and string.find(tostring(problem), "NOT EMPTY", 1, true) then
			job:Destroy()
			return fail(tostring(problem) .. ". Nothing was written, choose another offset")
		end
		return fail(
			tostring(problem)
				.. ". T.resume() continues"
				.. (if kind == "trial" then ", T.eraseTrial() removes it" else "; the quadrant is incomplete")
		)
	end
	job:SetAttribute("Phase", "done")
	local result = {
		ok = true,
		kind = kind,
		quadrant = D.quadrant,
		box = boxOf(job),
		mode = limits.mode,
		voxels = job:GetAttribute("Voxels"),
		sizeBefore = job:GetAttribute("SizeBefore"),
		terrainBefore = job:GetAttribute("TerrainBefore"),
		measuredBy = job:GetAttribute("MeasuredBy"),
		seconds = os.clock() - started,
	} :: any
	local measured, after = pcall(measure)
	if measured then
		result.sizeAfter, result.terrainAfter = after.total, after.terrain
		result.terrainMB = after.terrain - result.terrainBefore
	else
		result.sizeError = tostring(after)
	end
	if kind == "replace" then
		job:Destroy()
	end
	return result
end

local function ensureProbe()
	if limits == nil then
		local result = probe()
		assert(result.ok, result.error)
	end
end

local function begin(kind, quadrant, offsetX, offsetZ)
	local job = jobOf()
	if job then
		return fail(
			string.format(
				"ServerStorage.%s exists (%s %s, %s): T.resume() or T.eraseTrial() first",
				JOB,
				tostring(job:GetAttribute("Kind")),
				tostring(job:GetAttribute("Quadrant")),
				tostring(job:GetAttribute("Phase"))
			)
		)
	end
	local D = loadData(quadrant)
	local low, high = CLEAR_LOW, CLEAR_HIGH
	if kind == "trial" then
		local x, z, side = D.minX + offsetX, D.minZ + offsetZ, D.cells * CELL
		if x < MAP_HALF and x + side > -MAP_HALF and z < MAP_HALF and z + side > -MAP_HALF then
			return fail(
				string.format("the trial would touch the current map (+-%d): larger offset", MAP_HALF)
			)
		end
		low, high = BASE_Y, D.top
	end
	ensureProbe()
	local before = measure()
	return work(newJob(kind, D, offsetX, offsetZ, low, high, PHASES[kind][1], before), D)
end

local function erase()
	local job = jobOf()
	if job == nil then
		return fail("there is no trial")
	elseif job:GetAttribute("Kind") ~= "trial" then
		return fail("the open job is not a trial: T.resume()")
	elseif job:GetAttribute("Phase") == "scan" then
		job:Destroy() -- the box was still being checked: whatever stands there is not ours
		return { ok = true, verifiedBy = "nothing was written" }
	end
	ensureProbe()
	local box = boxOf(job)
	if job:GetAttribute("Phase") ~= "erase" and job:GetAttribute("Phase") ~= "verify" then
		job:SetAttribute("Next", 1)
		job:SetAttribute("Phase", "erase")
	end
	local verifiedBy = "CountCells is the same as before the trial"
	local ok, problem = pcall(function()
		if job:GetAttribute("Phase") == "erase" then
			run(job, { "erase" })
			local before = job:GetAttribute("CellsBefore")
			if before >= 0 and countCells() == before then
				return
			end
			job:SetAttribute("Next", 1)
			job:SetAttribute("Phase", "verify")
		end
		run(job, { "verify" })
		verifiedBy = "every cell of the box was read"
	end)
	if not ok then
		if string.find(tostring(problem), "NOT EMPTY", 1, true) then
			job:SetAttribute("Next", 1)
			job:SetAttribute("Phase", "erase")
		end
		return fail(
			"the trial is not verified as erased: " .. tostring(problem) .. ". Call T.eraseTrial() again"
		)
	end
	job:Destroy()
	return { ok = true, box = box, verifiedBy = verifiedBy }
end

-- ---------------------------------------------------------------------------------------------- public functions

function T.probe(opts)
	return exclusive(function()
		return probe(opts)
	end)
end

function T.trial(quadrant, offsetX, offsetZ)
	if type(offsetX) ~= "number" or type(offsetZ) ~= "number" then
		return fail("T.trial(quadrant, offsetX, offsetZ)")
	end
	return exclusive(function()
		return begin(
			"trial",
			quadrant,
			math.floor(offsetX / CELL + 0.5) * CELL,
			math.floor(offsetZ / CELL + 0.5) * CELL
		)
	end)
end

function T.replace(quadrant)
	return exclusive(function()
		return begin("replace", quadrant, 0, 0)
	end)
end

function T.eraseTrial()
	return exclusive(erase)
end

function T.resume()
	return exclusive(function()
		local job = jobOf()
		if job == nil then
			return fail("nothing to resume")
		end
		local phase = job:GetAttribute("Phase")
		if phase == "erase" or phase == "verify" then
			return erase()
		elseif phase == "done" then
			return fail("the trial is complete: T.eraseTrial() removes it")
		end
		local D = loadData(job:GetAttribute("Quadrant"))
		if D.build ~= job:GetAttribute("Build") then
			return fail(
				"the packed data changed since the start: "
					.. (
						if job:GetAttribute("Kind") == "trial"
							then "T.eraseTrial(), then start again"
							else "delete ServerStorage." .. JOB .. " and call T.replace() again"
					)
			)
		end
		ensureProbe()
		return work(job, D)
	end)
end

function T.stop()
	stopping = true
	return { ok = true, active = active() }
end

function T.status()
	local job = jobOf()
	return {
		ok = true,
		active = active(),
		kind = job and job:GetAttribute("Kind"),
		quadrant = job and job:GetAttribute("Quadrant"),
		phase = job and job:GetAttribute("Phase"),
		next = job and job:GetAttribute("Next"),
		chunks = job and math.ceil(job:GetAttribute("Cells") / CHUNK) ^ 2,
	}
end

-- For the Lune test only.
T._test = {
	loadData = loadData,
	columnHeight = columnHeight,
	columnMaterial = columnMaterial,
	pixelHeight = pixelHeight,
	pixelMaterial = pixelMaterial,
	chunkPlan = chunkPlan,
	chunkVoxels = chunkVoxels,
}

return T
