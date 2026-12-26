-- Run: lune run tests/studio-tools/terrain_import.test.luau
-- Runs tools/studio/vr_terrain_import.luau on a small packed quadrant (33 x 33 pixels, 256 studs) against a fake Terrain.
-- Not covered: the real Terrain calls (limits, speed, look, size in MB) and the Python packer.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local task = require("@lune/task")
local Support = require("./support")
local check, finish = Support.runner("terrain-import")

local Vector3, Region3, CFrame, Enum = roblox.Vector3, roblox.Region3, roblox.CFrame, roblox.Enum
local Material = Enum.Material
local N, STEP, SIDE = 33, 8, 256
local MIN_X, MIN_Z = -256, -256
local Y_MIN, Y_MAX = -100, 412

-- ---------------------------------------------------------------------------------------------- fake Terrain

-- The voxel limit is far below the documented 4,194,304, so that the tool has to split tall chunks.
-- Cells by integer key: { material, solid, liquid }. Occupancy in steps of 1/255 like the engine.
local function newTerrain()
	local terrain = { cells = {}, writes = 0, failAt = nil :: number?, limit = 70000 } :: any
	function terrain.key(x: number, y: number, z: number): number
		return ((x + 8192) * 16384 + (z + 8192)) * 4096 + (y + 1024)
	end
	local function bounds(region: any)
		local at, size = region.CFrame.Position, region.Size
		local out = {}
		for _, v in { at - size / 2, at + size / 2 } do
			for _, axis in { "X", "Y", "Z" } do
				local cell = v[axis] / 4
				assert(cell == math.floor(cell), "region is not aligned to the grid")
				table.insert(out, cell)
			end
		end
		assert(
			(out[4] - out[1]) * (out[5] - out[2]) * (out[6] - out[3]) <= terrain.limit,
			"region is too large"
		)
		return out
	end
	local function put(x, y, z, material, solid, liquid)
		solid, liquid = math.floor(solid * 255 + 0.5) / 255, math.floor(liquid * 255 + 0.5) / 255
		local empty = solid == 0 and liquid == 0
		terrain.cells[terrain.key(x, y, z)] = if empty then nil else { material, solid, liquid }
	end
	local function read(region, pick)
		local b, out = bounds(region), {}
		for x = b[1], b[4] - 1 do
			local plane = {}
			for y = b[2], b[5] - 1 do
				local row = {}
				for z = b[3], b[6] - 1 do
					table.insert(row, pick(terrain.cells[terrain.key(x, y, z)]))
				end
				table.insert(plane, row)
			end
			table.insert(out, plane)
		end
		return out
	end
	local function write(region, fn)
		terrain.writes += 1
		if terrain.failAt == terrain.writes then
			error("fake engine error")
		end
		local b = bounds(region)
		for x = b[1], b[4] - 1 do
			for y = b[2], b[5] - 1 do
				for z = b[3], b[6] - 1 do
					put(x, y, z, fn(x - b[1] + 1, y - b[2] + 1, z - b[3] + 1))
				end
			end
		end
	end
	local PICK = {
		SolidMaterial = function(c)
			return if c and c[2] > 0 then c[1] else Material.Air
		end,
		SolidOccupancy = function(c)
			return if c then c[2] else 0
		end,
		LiquidOccupancy = function(c)
			return if c then c[3] else 0
		end,
	}
	function terrain:ReadVoxelChannels(region, resolution, channels)
		assert(resolution == 4)
		local out = {}
		for _, name in channels do
			out[name] = read(region, PICK[name])
		end
		return out
	end
	function terrain:WriteVoxelChannels(region, resolution, data)
		assert(resolution == 4 and not terrain.old, "WriteVoxelChannels is not available")
		local m, s, l = data.SolidMaterial, data.SolidOccupancy, data.LiquidOccupancy
		write(region, function(i, j, k)
			return m[i][j][k], s[i][j][k], l[i][j][k]
		end)
	end
	function terrain:ReadVoxels(region, resolution)
		assert(resolution == 4)
		return read(region, function(c)
			return if c == nil then Material.Air elseif c[2] > 0 then c[1] else Material.Water
		end),
			read(region, function(c)
				return if c then math.max(c[2], c[3]) else 0
			end)
	end
	function terrain:WriteVoxels(region, resolution, materials, occupancy)
		assert(resolution == 4)
		write(region, function(i, j, k)
			local m, o = materials[i][j][k], occupancy[i][j][k]
			if m == Material.Water then
				return Material.Air, 0, o
			end
			return m, if m == Material.Air then 0 else o, 0
		end)
	end
	function terrain:FillBlock(frame, size, material)
		local b = bounds({ CFrame = frame, Size = size })
		for x = b[1], b[4] - 1 do
			for y = b[2], b[5] - 1 do
				for z = b[3], b[6] - 1 do
					put(x, y, z, material, if material == Material.Air then 0 else 1, 0)
				end
			end
		end
	end
	function terrain:CountCells()
		local count = 0
		for _ in terrain.cells do
			count += 1
		end
		return count
	end
	function terrain:Clear()
		error("Terrain:Clear() must never be called")
	end
	return terrain
end

-- ---------------------------------------------------------------------------------------------- packed quadrant

local NAMES = {
	"Grass",
	"Ground",
	"LeafyGrass",
	"Rock",
	"Snow",
	"Basalt",
	"Sandstone",
	"Sand",
	"Mud",
	"Slate",
	"CrackedLava",
}

-- West: a lake with a Sand bed. Middle: a cliff of 300 studs between two pixels. East: a plateau with lava on it.
local function sourceHeight(c: number, r: number): number
	if c <= 8 then
		return -14 + math.abs(r - 16) * 0.5
	elseif c <= 16 then
		return 6 + (c - 9) * 1.5 + r * 0.25
	end
	return 320 + math.sin(r) * 3
end
local function sourceMaterial(c: number, _r: number): string
	return if c <= 8 then "Sand" elseif c <= 16 then "Grass" elseif c >= 28 then "Snow" else "Rock"
end
local function sourceValue(c: number, r: number): number
	return math.floor((sourceHeight(c, r) - Y_MIN) / (Y_MAX - Y_MIN) * 65535 + 0.5)
end

local function encode(text: string): string
	local alphabet, out = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/", {}
	for i = 1, #text, 3 do
		local a, b, c = string.byte(text, i, i + 2)
		local bits = a * 65536 + (b or 0) * 256 + (c or 0)
		for n, shift in { 262144, 4096, 64, 1 } do
			local digit = bits // shift % 64 + 1
			local pad = (n == 3 and b == nil) or (n == 4 and c == nil)
			table.insert(out, if pad then "=" else string.sub(alphabet, digit, digit))
		end
	end
	return table.concat(out)
end

local function packed(): (string, { string })
	local bytes = {}
	for r = 0, N - 1 do
		for c = 0, N - 1 do
			local value = sourceValue(c, r)
			table.insert(bytes, string.char(value % 256, value // 256))
		end
	end
	for r = 0, N - 1 do
		for c = 0, N - 1 do
			table.insert(bytes, string.char((table.find(NAMES, sourceMaterial(c, r)) :: number) - 1))
		end
	end
	local data = table.concat(bytes)
	local a, b = 1, 0
	for i = 1, #data do
		a = (a + string.byte(data, i)) % 65521
		b = (b + a) % 65521
	end
	local chunks = {}
	for i = 1, #data, 1500 do
		table.insert(chunks, 'return "' .. encode(string.sub(data, i, i + 1499)) .. '"')
	end
	local manifest = string.format(
		'return { version = 1, build = "one", pixels = %d, step = %d, yMin = %d, yMax = %d, materials = { "%s" }, '
			.. 'quadrants = { ["00"] = { minX = %d, minZ = %d, chunks = %d, bytes = %d, adler = %d } }, '
			.. "lava = { { width = 20, points = { -80, -200, -80, -60 } }, { x = -60, z = -40, radius = 16 } } }",
		N,
		STEP,
		Y_MIN,
		Y_MAX,
		table.concat(NAMES, '", "'),
		MIN_X,
		MIN_Z,
		#chunks,
		#data,
		b * 65536 + a
	)
	return manifest, chunks
end

local MANIFEST, CHUNKS = packed()

local function setup()
	local terrain = newTerrain()
	local place = roblox.Instance.new("DataModel")
	local storage = place:GetService("ServerStorage")
	local function module(name, source, parent)
		local inst = roblox.Instance.new("ModuleScript")
		inst.Name, inst.Source, inst.Parent = name, source, parent
		return inst
	end
	local data = roblox.Instance.new("Folder")
	data.Name, data.Parent = "VR_TerrainData", storage
	module("Manifest", MANIFEST, data)
	for i, text in CHUNKS do
		module(string.format("T00_%02d", i), text, data)
	end
	local tools = roblox.Instance.new("Folder")
	tools.Name, tools.Parent = "_VR_Tools", storage
	module("Ambience", "", tools)
	local env = { terrain = terrain, storage = storage, data = data, running = false } :: any
	local game = {
		GetService = function(_, name)
			if name == "RunService" then
				return {
					IsRunning = function()
						return env.running
					end,
				}
			end
			return place:GetService(name)
		end,
	}
	env.tool = luau.load(fs.readFile("tools/studio/vr_terrain_import.luau"), {
		debugName = "vr_terrain_import",
		environment = {
			game = game,
			workspace = { Terrain = terrain },
			Vector3 = Vector3,
			Region3 = Region3,
			CFrame = CFrame,
			Enum = Enum,
			Instance = roblox.Instance,
			task = task,
			print = function() end,
			require = function(inst)
				if inst.Name == "Ambience" then
					return {
						size = function(opts)
							assert(opts == nil, "terrainMB would hide the terrain")
							local mb = terrain:CountCells() / 1000000
							return { ok = true, total = 5 + mb, parts = 5, terrain = mb }
						end,
					}
				end
				return luau.load(inst.Source, { debugName = inst.Name })()
			end,
		},
		injectGlobals = true,
	})()
	return env
end

local function bilinear(x: number, z: number): number
	local px, pz = (x - MIN_X) / STEP, (z - MIN_Z) / STEP
	local c, r = math.floor(px), math.floor(pz)
	local tx, tz = px - c, pz - r
	local function y(cc, rr)
		return Y_MIN + sourceValue(cc, rr) / 65535 * (Y_MAX - Y_MIN)
	end
	return (y(c, r) * (1 - tx) + y(c + 1, r) * tx) * (1 - tz)
		+ (y(c, r + 1) * (1 - tx) + y(c + 1, r + 1) * tx) * tz
end

-- Every column of the written quadrant against the source: solid without holes up to the height, water, material.
local function inspect(terrain, offsetX, offsetZ, mixed)
	local bad = { hole = 0, height = 0, water = 0, material = 0, seen = 0, lava = 0 }
	for i = 0, SIDE / 4 - 1 do
		for k = 0, SIDE / 4 - 1 do
			local x, z = MIN_X + i * 4 + 2, MIN_Z + k * 4 + 2
			local want = bilinear(x, z)
			local cx, cz = (x - 2 + offsetX) // 4, (z - 2 + offsetZ) // 4
			local c, r = math.floor((x - MIN_X) / STEP + 0.5), math.floor((z - MIN_Z) / STEP + 0.5)
			local name = sourceMaterial(c, r)
			local onLine = (x + 80) ^ 2 + (z - math.clamp(z, -200, -60)) ^ 2 <= 100 -- round ends
			if onLine or (x + 60) ^ 2 + (z + 40) ^ 2 <= 16 ^ 2 then
				name = "CrackedLava"
				bad.lava += 1
			elseif want < 0 then
				name = "Sand"
			end
			local top = want // 4
			for y = -25, 90 do
				local cell = terrain.cells[terrain.key(cx, y, cz)]
				local solid, liquid = if cell then cell[2] else 0, if cell then cell[3] else 0
				local expected = math.clamp((want - y * 4) / 4, 0, 1)
				if y < top and solid ~= 1 then
					bad.hole += 1
				elseif mixed and math.abs(solid - expected) > 0.004 then
					bad.height += 1
				elseif not mixed and liquid == 0 and math.abs(solid - expected) > 0.004 then
					bad.height += 1
				end
				local wet = want < 0 and y < 0 and expected < 1
				if mixed and liquid ~= (if wet then 1 else 0) then
					bad.water += 1
				elseif not mixed and solid + liquid == 0 and wet then
					bad.water += 1
				end
				if y == top - 1 and (cell == nil or cell[1] ~= (Material :: any)[name]) then
					bad.material += 1
				end
			end
			bad.seen += 1
		end
	end
	return bad
end

local function same(a, b): boolean
	for key, cell in a do
		if b[key] == nil or b[key][1] ~= cell[1] or b[key][2] ~= cell[2] or b[key][3] ~= cell[3] then
			return false
		end
	end
	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

-- ---------------------------------------------------------------------------------------------- decode, interpolation

do
	local env = setup()
	local inner = env.tool._test
	local D = inner.loadData("00")
	local wrong = 0
	for r = 0, N - 1 do
		for c = 0, N - 1 do
			local y = Y_MIN + sourceValue(c, r) / 65535 * (Y_MAX - Y_MIN)
			if
				math.abs(inner.pixelHeight(D, c, r) - y) > 1e-6
				or inner.pixelMaterial(D, c, r) ~= (Material :: any)[sourceMaterial(c, r)]
			then
				wrong += 1
			end
		end
	end
	check("every pixel comes back from base64", wrong == 0 and D.cells == 64, wrong)
	local off = 0
	for i = 0, 63 do
		for k = 0, 63 do
			local want = bilinear(MIN_X + i * 4 + 2, MIN_Z + k * 4 + 2)
			off = math.max(off, math.abs(inner.columnHeight(D, i, k) - want))
		end
	end
	check("heights are bilinear between the pixels", off < 1e-6, off)
	env.data.T00_02.Source = 'return "AAAA"'
	check("damaged data is refused", not pcall(inner.loadData, "00"))
end

-- ---------------------------------------------------------------------------------------------- probe, trial, erase

for _, old in { false, true } do
	local label = if old then " (WriteVoxels)" else ""
	local env = setup()
	local T, terrain = env.tool, env.terrain
	terrain.old = old
	terrain:FillBlock(CFrame.new(0, -10, 0), Vector3.new(200, 20, 200), Material.Grass) -- the current map
	local before = table.clone(terrain.cells)

	local probed = T.probe()
	check(
		"probe finds the write call and leaves nothing behind" .. label,
		probed.ok
			and probed.mode == (if old then "WriteVoxels" else "WriteVoxelChannels")
			and probed.maxVoxels == 65536
			and same(before, terrain.cells),
		probed.error
	)
	check("a trial on the current map is refused" .. label, not T.trial("00", 1000, 0).ok)
	local result = T.trial("00", 12001, 0)
	check(
		"trial snaps to 4 studs and reports the size" .. label,
		result.ok
			and result.box[1] == MIN_X + 12000
			and result.measuredBy == "Ambience.size"
			and result.sizeAfter > result.sizeBefore,
		result.error
	)
	local bad = inspect(terrain, 12000, 0, not old)
	check("no holes, also on the cliff" .. label, bad.hole == 0 and bad.seen == 4096, bad.hole)
	check("top cells are partly filled" .. label, bad.height == 0, bad.height)
	check("water up to 0 and nowhere else" .. label, bad.water == 0, bad.water)
	check(
		"materials of the nearest pixel, Sand bed, lava" .. label,
		bad.material == 0 and bad.lava > 50,
		bad.material
	)
	local kept = true
	for key, cell in before do
		kept = kept and terrain.cells[key] == cell
	end
	check("the current map is untouched" .. label, kept)
	check("a second trial is refused while one stands" .. label, not T.trial("00", -12000, 0).ok)
	local erased = T.eraseTrial()
	check(
		"eraseTrial removes everything" .. label,
		erased.ok and same(before, terrain.cells) and env.storage:FindFirstChild("VR_TerrainJob") == nil,
		erased.error
	)
end

-- ---------------------------------------------------------------------------------------------- abort, resume, foreign terrain

do
	local env = setup()
	local T, terrain = env.tool, env.terrain
	T.probe()
	terrain.failAt = terrain.writes + 3
	local result = T.trial("00", 12000, 0)
	local status = T.status()
	check(
		"an engine error stops the trial",
		not result.ok and status.phase == "write" and status.next == 3,
		result.error
	)
	check("eraseTrial works after an abort", T.eraseTrial().ok and next(terrain.cells) == nil)

	terrain.failAt = terrain.writes + 2
	T.trial("00", 12000, 0)
	result = T.resume()
	local bad = inspect(terrain, 12000, 0, true)
	check(
		"resume finishes the same terrain",
		result.ok and bad.hole + bad.height + bad.water + bad.material == 0,
		result.error
	)
	-- Something else appears elsewhere: CountCells differs, so every cell of the box has to be read.
	terrain:FillBlock(CFrame.new(-9998, 2, 2), Vector3.new(4, 4, 4), Material.Rock)
	result = T.eraseTrial()
	check(
		"eraseTrial reads the box when the count differs",
		result.ok and string.find(result.verifiedBy, "every cell") ~= nil and terrain:CountCells() == 1,
		result.error
	)
end

do
	local env = setup()
	local T, terrain = env.tool, env.terrain
	T.probe()
	terrain:FillBlock(CFrame.new(11902, 302, -98), Vector3.new(4, 4, 4), Material.Rock)
	local before = table.clone(terrain.cells)
	local result = T.trial("00", 12000, 0)
	check(
		"foreign terrain in the box: refused, nothing changed, nothing to erase",
		not result.ok and same(before, terrain.cells) and not T.eraseTrial().ok,
		result.error
	)
	env.running = true
	check("refused during a playtest", not T.replace("00").ok)
end

-- ---------------------------------------------------------------------------------------------- replace

do
	local env = setup()
	local T, terrain = env.tool, env.terrain
	-- Old map: higher and deeper than the new one, and larger.
	for y = -180, 780, 40 do
		terrain:FillBlock(CFrame.new(-150, y, -150), Vector3.new(300, 40, 300), Material.Slate)
	end
	local result = T.replace("00")
	local bad = inspect(terrain, 0, 0, true)
	check(
		"replace writes at the real place",
		result.ok and bad.hole + bad.height + bad.water + bad.material == 0,
		result.error
	)
	local high = 0
	for i = 0, 63 do
		for y = 90, 199 do
			if terrain.cells[terrain.key(-64 + i, y, -30)] then
				high += 1
			end
		end
	end
	check("nothing of the old map is left above", high == 0, high)
	check(
		"the old map next to the quadrant stays",
		terrain.cells[terrain.key(-70, 0, -30)] ~= nil and terrain.cells[terrain.key(-30, 0, -70)] ~= nil
	)
	check("replace leaves no job behind", T.status().phase == nil)
end

finish()
