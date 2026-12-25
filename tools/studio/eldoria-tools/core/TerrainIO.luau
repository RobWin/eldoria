--!strict
-- Voxel writing with a backup, shared by every module that edits Terrain (mountain, valley, lake, ...).
-- paint() lets a module change voxels chunk by chunk and records exactly what changed (old and new value), so
-- restore() can undo it later without destroying terrain that existed before or was edited afterwards.
-- Pure Luau: Terrain and region creation are injected through `services` (Terrain, makeRegion, yield?).

local TerrainIO = {}

TerrainIO.VOXEL = 4
TerrainIO.CHUNK = 20 -- voxel columns along x per read/write (keeps each call far below the 4,194,304-voxel limit)
local TOLERANCE = 0.04 -- occupancy is stored with limited precision; compare with a margin

local CHANNELS = { "SolidMaterialIndex", "SolidOccupancy" }

export type Box = { minX: number, minY: number, minZ: number, nx: number, ny: number, nz: number }
export type ChunkRecord = {
	minX: number,
	minY: number,
	minZ: number,
	nx: number,
	ny: number,
	nz: number,
	key: { number },
	oldOcc: { number },
	oldMat: { number },
	newOcc: { number },
	newMat: { number },
}
export type Record = { chunks: { ChunkRecord }, changed: number }

local function read(services: any, c: Box)
	local v = TerrainIO.VOXEL
	local region =
		services.makeRegion(c.minX, c.minY, c.minZ, c.minX + c.nx * v, c.minY + c.ny * v, c.minZ + c.nz * v)
	local data = services.Terrain:ReadVoxelChannels(region, v, CHANNELS)
	return data.SolidMaterialIndex, data.SolidOccupancy
end

local function write(services: any, c: Box, mat: any, occ: any)
	local v = TerrainIO.VOXEL
	local region =
		services.makeRegion(c.minX, c.minY, c.minZ, c.minX + c.nx * v, c.minY + c.ny * v, c.minZ + c.nz * v)
	services.Terrain:WriteVoxelChannels(region, v, { SolidMaterialIndex = mat, SolidOccupancy = occ })
end

local function decode(chunk: ChunkRecord, key: number): (number, number, number)
	local rest = key - 1
	local per = chunk.ny * chunk.nz
	local i = rest // per
	rest -= i * per
	local j = rest // chunk.nz
	return i + 1, j + 1, rest - j * chunk.nz + 1
end

-- Ground height lookup straight from the voxels (the render mesh can sit 2-3 studs higher, which would leave a rim at the
-- foot of anything built on it). Reads the terrain in blocks of 25 x 25 columns on demand and caches them, so create a new
-- sampler for every generate (the cache goes stale as soon as terrain is written). Returns 0 for empty columns.
function TerrainIO.groundSampler(services: any, minY: number, maxY: number): (number, number) -> number
	local v, block = TerrainIO.VOXEL, 25
	local ny = (maxY - minY) // v
	local cache: { [string]: { { number } } } = {}
	return function(x: number, z: number): number
		local cx, cz = math.floor(x / v), math.floor(z / v)
		local bx, bz = math.floor(cx / block), math.floor(cz / block)
		local key = bx .. "," .. bz
		local heights = cache[key]
		if heights == nil then
			local c: Box =
				{ minX = bx * block * v, minY = minY, minZ = bz * block * v, nx = block, ny = ny, nz = block }
			local _, occ = read(services, c)
			heights = {}
			for i = 1, block do
				local col = table.create(block)
				for k = 1, block do
					local h = 0
					for j = ny, 1, -1 do
						local o = occ[i][j][k]
						if o > 0 then
							h = minY + (j - 1) * v + o * v
							break
						end
					end
					col[k] = h
				end
				heights[i] = col
			end
			cache[key] = heights
		end
		return heights[cx - bx * block + 1][cz - bz * block + 1]
	end
end

-- Restores every voxel of the record whose current value still equals what was written. Returns counts.
function TerrainIO.restore(services: any, record: Record): { restored: number, kept: number }
	local restored, kept = 0, 0
	for _, chunk in record.chunks do
		local mat, occ = read(services, chunk)
		local any = false
		for n, key in chunk.key do
			local i, j, k = decode(chunk, key)
			local cur = occ[i][j][k]
			local same = math.abs(cur - chunk.newOcc[n]) <= TOLERANCE
				and (chunk.newOcc[n] <= TOLERANCE or mat[i][j][k] == chunk.newMat[n])
			if same then
				occ[i][j][k] = chunk.oldOcc[n]
				mat[i][j][k] = chunk.oldMat[n]
				restored += 1
				any = true
			else
				kept += 1
			end
		end
		if any then
			write(services, chunk, mat, occ)
		end
		if services.yield then
			services.yield()
		end
	end
	return { restored = restored, kept = kept }
end

-- Runs fn on every chunk of the box. fn receives a handle:
--   h.i0 (columns before this chunk), h.nx/ny/nz, h.minX/minY/minZ (world studs of this chunk),
--   h.get(i, j, k) -> occupancy, material index;  h.set(i, j, k, occupancy, material)   (1-based inside the chunk)
-- Writes each chunk back and returns the record. If anything fails, what was already written is restored and the
-- error is re-raised, so a failed run leaves the terrain as it was.
function TerrainIO.paint(services: any, box: Box, fn: (any) -> ()): Record
	local record: Record = { chunks = {}, changed = 0 }
	local ok, err = pcall(function()
		local i0 = 0
		while i0 < box.nx do
			local nx = math.min(TerrainIO.CHUNK, box.nx - i0)
			local c: Box = {
				minX = box.minX + i0 * TerrainIO.VOXEL,
				minY = box.minY,
				minZ = box.minZ,
				nx = nx,
				ny = box.ny,
				nz = box.nz,
			}
			local mat, occ = read(services, c)
			local cr: ChunkRecord = {
				minX = c.minX,
				minY = c.minY,
				minZ = c.minZ,
				nx = nx,
				ny = c.ny,
				nz = c.nz,
				key = {},
				oldOcc = {},
				oldMat = {},
				newOcc = {},
				newMat = {},
			}
			local at: { [number]: number } = {}
			local handle = {
				i0 = i0,
				nx = nx,
				ny = c.ny,
				nz = c.nz,
				minX = c.minX,
				minY = c.minY,
				minZ = c.minZ,
				get = function(i: number, j: number, k: number): (number, number)
					return occ[i][j][k], mat[i][j][k]
				end,
				set = function(i: number, j: number, k: number, o: number, m: number)
					local key = ((i - 1) * c.ny + (j - 1)) * c.nz + k
					local n = at[key]
					if n == nil then
						if math.abs(occ[i][j][k] - o) < 1e-6 and mat[i][j][k] == m then
							return
						end
						n = #cr.key + 1
						at[key] = n
						cr.key[n], cr.oldOcc[n], cr.oldMat[n] = key, occ[i][j][k], mat[i][j][k]
					end
					cr.newOcc[n], cr.newMat[n] = o, m
					occ[i][j][k], mat[i][j][k] = o, m
				end,
			}
			-- register the chunk before writing, so a failed write is restored too
			table.insert(record.chunks, cr)
			fn(handle)
			if #cr.key > 0 then
				write(services, c, mat, occ)
				record.changed += #cr.key
			end
			if services.yield then
				services.yield()
			end
			i0 += nx
		end
	end)
	if not ok then
		pcall(TerrainIO.restore, services, record)
		error(err, 0)
	end
	return record
end

return TerrainIO
