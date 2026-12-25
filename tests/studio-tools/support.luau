-- Shared helpers for the Eldoria tools tests: loads plugin modules into Lune, a fake Terrain, and a tiny check runner.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")

local Support = {}

local ROOT = "tools/studio/eldoria-tools/"

-- Loads a plugin file. `tree` stands for `script` (script.Parent.X lookups); require returns its argument unchanged.
function Support.load(path: string, tree: any?): any
	return luau.load(fs.readFile(ROOT .. path), {
		debugName = path,
		environment = {
			script = tree or {},
			require = function(m: any): any
				return m
			end,
		},
		injectGlobals = true,
	})()
end

function Support.stack(): any
	local registry = Support.load("core/Registry.luau")
	local inputState = Support.load("core/InputState.luau")
	local terrainMath = Support.load("lib/TerrainMath.luau")
	local terrainIO = Support.load("core/TerrainIO.luau")
	local controller =
		Support.load("core/Controller.luau", { Parent = { Registry = registry, InputState = inputState } })
	local mountain = Support.load(
		"modules/mountain.luau",
		{ Parent = { Parent = { lib = { TerrainMath = terrainMath }, core = { TerrainIO = terrainIO } } } }
	)
	return {
		Registry = registry,
		InputState = inputState,
		TerrainMath = terrainMath,
		TerrainIO = terrainIO,
		Controller = controller,
		mountain = mountain,
	}
end

-- Fake Terrain: sparse voxel store (4-stud grid), occupancy quantised to 1/255 like the engine, strict region checks.
function Support.fakeTerrain()
	local T = { voxels = {}, reads = 0, writes = 0, slots = {} }
	local function key(x: number, y: number, z: number): string
		return x .. "," .. y .. "," .. z
	end
	function T.makeRegion(x0, y0, z0, x1, y1, z1)
		return { x0 = x0, y0 = y0, z0 = z0, x1 = x1, y1 = y1, z1 = z1 }
	end
	local function check(r: any)
		for _, v in { r.x0, r.y0, r.z0, r.x1, r.y1, r.z1 } do
			assert(v % 4 == 0, "region is not aligned to the 4-stud grid")
		end
		assert(
			((r.x1 - r.x0) // 4) * ((r.y1 - r.y0) // 4) * ((r.z1 - r.z0) // 4) <= 4194304,
			"region above the voxel limit"
		)
	end
	function T:ReadVoxelChannels(r: any, res: number, channels: { string })
		assert(res == 4, "resolution must be 4")
		check(r)
		self.reads += 1
		local mat, occ = {}, {}
		for i = 1, (r.x1 - r.x0) // 4 do
			mat[i], occ[i] = {}, {}
			for j = 1, (r.y1 - r.y0) // 4 do
				mat[i][j], occ[i][j] = {}, {}
				for k = 1, (r.z1 - r.z0) // 4 do
					local v = self.voxels[key(r.x0 // 4 + i - 1, r.y0 // 4 + j - 1, r.z0 // 4 + k - 1)]
					mat[i][j][k] = if v then v[2] else 1
					occ[i][j][k] = if v then v[1] else 0
				end
			end
		end
		return { SolidMaterialIndex = mat, SolidOccupancy = occ }
	end
	function T:WriteVoxelChannels(r: any, res: number, data: any)
		assert(res == 4, "resolution must be 4")
		check(r)
		self.writes += 1
		for i = 1, (r.x1 - r.x0) // 4 do
			for j = 1, (r.y1 - r.y0) // 4 do
				for k = 1, (r.z1 - r.z0) // 4 do
					local o = math.floor(data.SolidOccupancy[i][j][k] * 255 + 0.5) / 255
					local m = data.SolidMaterialIndex[i][j][k]
					local kk = key(r.x0 // 4 + i - 1, r.y0 // 4 + j - 1, r.z0 // 4 + k - 1)
					if o == 0 and m == 1 then
						self.voxels[kk] = nil
					else
						self.voxels[kk] = { o, m }
					end
				end
			end
		end
	end
	function T:GetMaterialSlot(slot: number): any
		return self.slots[slot]
	end
	-- fills ground up to groundFn(x, z) over [x0, x1] x [z0, z1] (stud coordinates, multiples of 4), material `mat`
	function T:fillGround(
		x0: number,
		z0: number,
		x1: number,
		z1: number,
		groundFn: (number, number) -> number,
		mat: number
	)
		for x = x0, x1 - 4, 4 do
			for z = z0, z1 - 4, 4 do
				local g = groundFn(x + 2, z + 2)
				local y = -16
				while y < g do
					local o = math.clamp((g - y) / 4, 0, 1)
					self.voxels[key(x // 4, y // 4, z // 4)] = { math.floor(o * 255 + 0.5) / 255, mat }
					y += 4
				end
			end
		end
	end
	function T:dump(): { [string]: any }
		local out = {}
		for k, v in self.voxels do
			out[k] = v[1] .. "/" .. v[2]
		end
		return out
	end
	function T:voxel(x: number, y: number, z: number): (number, number)
		local v = self.voxels[key(x // 4, y // 4, z // 4)]
		return if v then v[1] else 0, if v then v[2] else 1
	end
	return T
end

function Support.services(terrain: any, groundFn: ((number, number) -> number)?): any
	local log = {}
	return {
		Terrain = terrain,
		Workspace = {},
		makeRegion = terrain.makeRegion,
		sampleHeight = groundFn or function()
			return 0
		end,
		ensureSlot = function(slot: number, material: string, tint: any)
			terrain.slots[slot] = { material = material, tint = tint }
		end,
		history = {
			begin = function(name: string)
				table.insert(log, "begin " .. name)
				return #log
			end,
			finish = function(_, commit: boolean)
				table.insert(log, if commit then "commit" else "cancel")
			end,
		},
		log = log,
	}
end

function Support.runner(name: string)
	local failures = 0
	local function check(label: string, ok: boolean, detail: any?)
		if ok then
			print("PASS " .. name .. ": " .. label)
		else
			failures += 1
			print(
				"FAIL " .. name .. ": " .. label .. (if detail ~= nil then (" " .. tostring(detail)) else "")
			)
		end
	end
	local function finish()
		if failures > 0 then
			process.exit(1)
		end
	end
	return check, finish
end

return Support
