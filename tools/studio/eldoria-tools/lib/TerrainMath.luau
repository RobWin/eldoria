--!strict
-- Pure heightmap and material rules for a mountain made of Roblox Terrain. No Instances, no Roblox API:
-- runs in Lune tests and inside the Studio plugin (modules/mountain.luau).
-- Units: studs. One voxel = 4 studs (Terrain write resolution).

local TerrainMath = {}

export type Summit = { x: number, z: number, height: number, radius: number }
export type Spec = {
	seed: number,
	summits: { Summit },
	size: number, -- square footprint, studs, centred on the origin (multiple of 4)
	maxHeight: number,
	scale: number?, -- final multiplier on the height (calibrated so the summit matches the requested height)
	ridge: number, -- 0..1 strength of ridged detail
	snowLine: number, -- studs above base where snow starts (0 = no snow)
	snowBand: number,
	treeLine: number, -- grass is allowed below this height
	rockSlope: number, -- slope (rise per stud) above which the surface is rock
}

export type MaterialKey = "Grass" | "Ground" | "Rock" | "RockDark" | "Snow"

TerrainMath.VOXEL = 4

local function hash2(ix: number, iz: number, seed: number): number
	local h = bit32.bxor(ix * 73856093, iz * 19349663, seed * 83492791 + 1)
	h = bit32.bxor(h, bit32.lshift(h, 13))
	h = bit32.bxor(h, bit32.rshift(h, 17))
	h = bit32.bxor(h, bit32.lshift(h, 5))
	return h / 4294967296
end

local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

function TerrainMath.noise(x: number, z: number, seed: number): number
	local ix, iz = math.floor(x), math.floor(z)
	local fx, fz = smooth(x - ix), smooth(z - iz)
	local a = hash2(ix, iz, seed)
	local b = hash2(ix + 1, iz, seed)
	local c = hash2(ix, iz + 1, seed)
	local d = hash2(ix + 1, iz + 1, seed)
	return (a + (b - a) * fx + (c - a) * fz + (a - b - c + d) * fx * fz) * 2 - 1
end

local function fbm(x: number, z: number, seed: number, octaves: number): number
	local sum, amp, freq, norm = 0, 1, 1, 0
	for i = 1, octaves do
		sum += TerrainMath.noise(x * freq, z * freq, seed + i * 17) * amp
		norm += amp
		amp *= 0.5
		freq *= 2
	end
	return sum / norm
end

-- Surface height above the base plane at (x, z), studs.
function TerrainMath.heightAt(spec: Spec, x: number, z: number): number
	local wx = x + fbm(x * 0.004, z * 0.004, spec.seed + 1, 3) * 40
	local wz = z + fbm(x * 0.004 + 9.1, z * 0.004 - 4.3, spec.seed + 2, 3) * 40
	local sum = 0
	for _, s in ipairs(spec.summits) do
		local dx, dz = wx - s.x, wz - s.z
		local d2 = (dx * dx + dz * dz) / (s.radius * s.radius)
		sum += s.height * math.exp(-d2 * 1.6)
	end
	sum = spec.maxHeight * (1 - math.exp(-sum / spec.maxHeight)) -- soft cap so overlapping summits do not pile up
	local rel = math.clamp(sum / spec.maxHeight, 0, 1)
	local ridged = 1 - math.abs(fbm(x * 0.012, z * 0.012, spec.seed + 3, 4))
	local detail = (1 - spec.ridge * 0.6) + spec.ridge * 1.1 * ridged * ridged
	local h = sum * detail * (0.55 + 0.45 * rel)
	-- fade to the base plane at the footprint edge
	local r = math.sqrt(x * x + z * z) / (spec.size * 0.5)
	local edge = 1 - smooth(math.clamp((r - 0.7) / 0.3, 0, 1))
	return math.max(h * edge * (spec.scale or 1), 0)
end

-- Slope as rise per stud (central difference, one voxel).
function TerrainMath.slopeAt(spec: Spec, x: number, z: number): number
	local e = TerrainMath.VOXEL
	local dx = (TerrainMath.heightAt(spec, x + e, z) - TerrainMath.heightAt(spec, x - e, z)) / (2 * e)
	local dz = (TerrainMath.heightAt(spec, x, z + e) - TerrainMath.heightAt(spec, x, z - e)) / (2 * e)
	return math.sqrt(dx * dx + dz * dz)
end

-- Material of the surface layer. Borders are broken up with noise so they are organic, not contour lines.
function TerrainMath.surfaceMaterial(spec: Spec, x: number, z: number, h: number, slope: number): MaterialKey
	local n = fbm(x * 0.03, z * 0.03, spec.seed + 5, 3)
	local n2 = fbm(x * 0.09 + 3.0, z * 0.09, spec.seed + 6, 2)
	if spec.snowLine > 0 then
		local f = (h - spec.snowLine) / math.max(spec.snowBand, 1) + n * 0.25
		if f > 0 and slope < spec.rockSlope * 1.6 then
			return "Snow"
		end
	end
	if slope > spec.rockSlope * (1 + n * 0.3) then
		return if n2 > 0.2 then "RockDark" else "Rock"
	end
	if h > spec.treeLine * (1 + n * 0.2) and slope > spec.rockSlope * 0.55 then
		return "Rock"
	end
	if slope > spec.rockSlope * 0.85 and n2 > -0.1 then
		return "Ground"
	end
	return "Grass"
end

-- Occupancy of the voxel whose bottom is at y0 under a surface at height h (smooth surface through partial fill).
function TerrainMath.occupancy(h: number, y0: number): number
	return math.clamp((h - y0) / TerrainMath.VOXEL, 0, 1)
end

-- Depth of the solid skirt below the base plane: none where the mountain meets the ground (h about 0), so the foot
-- blends into existing terrain instead of forming a slab; DEPTH studs under the real mass.
function TerrainMath.skirtDepth(h: number, depth: number): number
	return depth * smooth(math.clamp(h / 10, 0, 1))
end

-- Occupancy of a voxel (bottom y0) in a column with surface height h and skirt depth sd (surface and bottom both smooth).
function TerrainMath.columnOccupancy(h: number, y0: number, sd: number): number
	local top = math.clamp((h - y0) / TerrainMath.VOXEL, 0, 1)
	local bottom = math.clamp((y0 + TerrainMath.VOXEL + sd) / TerrainMath.VOXEL, 0, 1)
	return math.min(top, bottom)
end

-- Height of the existing ground in one column, from the occupancies of its voxels (bottom to top, first voxel starts at yBottom).
-- Returns yBottom when the column is empty.
function TerrainMath.columnSurface(occ: { number }, yBottom: number): number
	for j = #occ, 1, -1 do
		if occ[j] > 0 then
			return yBottom + (j - 1) * TerrainMath.VOXEL + occ[j] * TerrainMath.VOXEL
		end
	end
	return yBottom
end

-- Ground-relative occupancy: the mountain (height m above the existing ground g) sits on the ground. Merging with the
-- existing terrain keeps the denser voxel, so only the part above the ground is added.
function TerrainMath.groundedOccupancy(g: number, m: number, y0: number): number
	return math.clamp((g + m - y0) / TerrainMath.VOXEL, 0, 1)
end

export type Column = { height: number, material: MaterialKey }

-- Heights and surface materials on the voxel grid (cell centres). Returns cells[ix][iz], 1-based, n x n.
function TerrainMath.columns(spec: Spec): ({ { Column } }, number)
	local n = spec.size // TerrainMath.VOXEL
	local half = spec.size / 2
	local cells = {}
	for ix = 1, n do
		local col = {}
		local x = (ix - 0.5) * TerrainMath.VOXEL - half
		for iz = 1, n do
			local z = (iz - 0.5) * TerrainMath.VOXEL - half
			local h = TerrainMath.heightAt(spec, x, z)
			col[iz] = {
				height = h,
				material = TerrainMath.surfaceMaterial(spec, x, z, h, TerrainMath.slopeAt(spec, x, z)),
			}
		end
		cells[ix] = col
	end
	return cells, n
end

-- Deterministic FNV-1a hash of the generated voxels (heights rounded to 1/16 stud, material ids), for regression tests.
function TerrainMath.hash(spec: Spec): number
	local cells, n = TerrainMath.columns(spec)
	local ids: { [string]: number } = { Grass = 1, Ground = 2, Rock = 3, RockDark = 4, Snow = 5 }
	local h = 2166136261
	for ix = 1, n do
		for iz = 1, n do
			local c = cells[ix][iz]
			local v = math.floor(c.height * 16 + 0.5) * 8 + ids[c.material]
			h = bit32.bxor(h, bit32.band(v, 0xFFFFFFFF))
			h = (h * 16777619) % 4294967296
		end
	end
	return h
end

export type MountainParams = {
	height: number?,
	width: number?,
	ruggedness: number?,
	seed: number?,
	snow: boolean?,
}

TerrainMath.MOUNTAIN_DEFAULTS = { height = 240, width = 600, ruggedness = 0.35, seed = 7, snow = true }

-- Base layout (for width 600, height 240): four summits. Positions are jittered per seed, relative to seed 7 (no jitter).
local BASE_SUMMITS = {
	{ x = -90, z = 0, height = 230, radius = 190 },
	{ x = 50, z = 24, height = 180, radius = 150 },
	{ x = 110, z = -40, height = 120, radius = 120 },
	{ x = -10, z = -70, height = 130, radius = 130 },
}
local BASE_SEED = 7

-- Spec for a mountain. height = approximate summit height in studs, width = footprint edge (rounded to a multiple of 8),
-- ruggedness 0..1 (ridged detail and rock share), seed, snow on or off.
function TerrainMath.mountainSpec(p: MountainParams): Spec
	local d = TerrainMath.MOUNTAIN_DEFAULTS
	local height = math.clamp(p.height or d.height, 20, 1000)
	local width = math.clamp(p.width or d.width, 80, 2000)
	local rugged = math.clamp(p.ruggedness or d.ruggedness, 0, 1)
	local seed = math.floor(p.seed or d.seed)
	local snow = if p.snow == nil then d.snow else p.snow
	local k, hk = width / 600, height / 240
	local summits = {}
	for i, s in ipairs(BASE_SUMMITS) do
		local jx = (hash2(i, 1, seed) - hash2(i, 1, BASE_SEED)) * 0.16 * width
		local jz = (hash2(i, 2, seed) - hash2(i, 2, BASE_SEED)) * 0.16 * width
		table.insert(
			summits,
			{ x = s.x * k + jx, z = s.z * k + jz, height = s.height * hk, radius = s.radius * k }
		)
	end
	local spec: Spec = {
		seed = seed,
		summits = summits,
		size = math.floor(width / 8 + 0.5) * 8,
		maxHeight = 260 * hk,
		scale = 1,
		ridge = rugged,
		snowLine = if snow then 195 * hk else 0,
		snowBand = 40 * hk,
		treeLine = 175 * hk,
		rockSlope = 0,
	}
	-- calibrate: the noise warp and the soft cap lower the summit by 5-20 percent; scale so it matches `height`
	local half, peak, steps = spec.size / 2, 0, 48
	for ix = 0, steps do
		for iz = 0, steps do
			peak = math.max(
				peak,
				TerrainMath.heightAt(spec, -half + spec.size * ix / steps, -half + spec.size * iz / steps)
			)
		end
	end
	spec.scale = if peak > 1 then math.clamp(height / peak, 0.6, 1.8) else 1
	-- steeper flanks (taller or narrower) need a higher threshold to keep the rock share; more rugged lowers it
	spec.rockSlope = math.clamp((1.75 - (rugged - 0.35)) * hk / k * (spec.scale or 1), 0.9, 3.5)
	return spec
end

-- Preset: a Greenvale ridge comparable to env-mtn-greenvale-ridge-b (about 230 studs high, 600 wide).
function TerrainMath.greenvaleRidge(seed: number): Spec
	return TerrainMath.mountainSpec({ seed = seed })
end

return TerrainMath
