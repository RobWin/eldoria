--!strict
-- Module "Berg": a mountain made of Roblox Terrain, built on top of the existing ground with a soft foot.
-- Shape math lives in lib/TerrainMath.luau (pure); voxel writing and backup in core/TerrainIO.luau.

local TerrainMath = require(script.Parent.Parent.lib.TerrainMath)
local TerrainIO = require(script.Parent.Parent.core.TerrainIO)

local V = TerrainMath.VOXEL

-- Custom material slots (slots 2-22 are engine defaults; Zentrum and Reich-Menschen use 23-30).
local SLOTS = {
	Grass = { slot = 40, material = "Grass", tint = { 96, 140, 64 } },
	Ground = { slot = 41, material = "Ground", tint = { 118, 98, 70 } },
	Rock = { slot = 42, material = "Rock", tint = { 150, 150, 146 } },
	RockDark = { slot = 43, material = "Slate", tint = { 88, 92, 100 } },
	Snow = { slot = 44, material = "Snow", tint = { 240, 244, 250 } },
}
local DEEP_ROCK = 40 -- studs below the surface where the mass is Rock whatever the surface material
local ANCHOR_DEPTH = 8 -- the mountain reaches this far below the existing ground, so it never floats

local M = {}

M.id = "berg"
M.title = "Berg"
M.inputs = "point"
M.params = {
	{ key = "height", label = "Höhe (Studs)", type = "number", default = 240, min = 40, max = 600 },
	{ key = "width", label = "Breite (Studs)", type = "number", default = 600, min = 200, max = 1200 },
	{ key = "ruggedness", label = "Schroffheit (0–1)", type = "number", default = 0.35, min = 0, max = 1 },
	{ key = "seed", label = "Seed", type = "number", default = 7, min = 0, max = 99999 },
	{ key = "snow", label = "Schnee", type = "boolean", default = true },
}

-- Pure: heights, surface materials and the existing ground under every voxel column of the footprint.
function M.plan(params: any, input: any, sampleHeight: (number, number) -> number): any
	local point = input.point
	assert(point ~= nil, "Berg braucht einen Punkt")
	local spec = TerrainMath.mountainSpec({
		height = params.height,
		width = params.width,
		ruggedness = params.ruggedness,
		seed = params.seed,
		snow = params.snow,
	})
	local cx, cz = math.floor(point.x / V + 0.5) * V, math.floor(point.z / V + 0.5) * V
	local cells, n = TerrainMath.columns(spec)
	local half = spec.size / 2
	local heights, mats, ground = table.create(n * n), table.create(n * n), table.create(n * n)
	local top, groundMin = -math.huge, math.huge
	for ix = 1, n do
		for iz = 1, n do
			local idx = (ix - 1) * n + iz
			local c = cells[ix][iz]
			local g = sampleHeight(cx - half + (ix - 0.5) * V, cz - half + (iz - 0.5) * V)
			heights[idx], mats[idx], ground[idx] = c.height, c.material, g
			if c.height > 0.5 then
				top = math.max(top, g + c.height)
				groundMin = math.min(groundMin, g)
			end
		end
	end
	if top == -math.huge then
		top, groundMin = 0, 0
	end
	local yMin = math.floor((groundMin - ANCHOR_DEPTH - 8) / V) * V
	return {
		originX = cx,
		originZ = cz,
		size = spec.size,
		n = n,
		heights = heights,
		mats = mats,
		ground = ground,
		yMin = yMin,
		ny = math.ceil((top + 8 - yMin) / V),
		top = top,
	}
end

function M.apply(plan: any, services: any): any
	for _, s in SLOTS do
		services.ensureSlot(s.slot, s.material, s.tint)
	end
	local n, half = plan.n, plan.size / 2
	local box = {
		minX = plan.originX - half,
		minY = plan.yMin,
		minZ = plan.originZ - half,
		nx = n,
		ny = plan.ny,
		nz = n,
	}
	local record = TerrainIO.paint(services, box, function(c)
		for i = 1, c.nx do
			local column = c.i0 + i
			for k = 1, n do
				local idx = (column - 1) * n + k
				local h = plan.heights[idx]
				if h > 0.5 then -- leave terrain (and its materials) alone where the mountain has no height
					local g = plan.ground[idx]
					local first = math.max(1, math.floor((g - ANCHOR_DEPTH - c.minY) / V) + 1)
					for j = first, c.ny do
						local y0 = c.minY + (j - 1) * V
						local o = TerrainMath.groundedOccupancy(g, h, y0)
						if o <= 0 then
							break
						end
						local old = c.get(i, j, k)
						if o > old then
							local deep = (g + h - (y0 + V)) > DEEP_ROCK
							c.set(i, j, k, o, SLOTS[if deep then "Rock" else plan.mats[idx]].slot)
						end
					end
				end
			end
		end
	end)
	record.summary = string.format(
		"%d x %d Studs, Gipfel %d Studs, %d Voxel geändert",
		plan.size,
		plan.size,
		math.floor(plan.top + 0.5),
		record.changed
	)
	record.origin = { x = plan.originX, z = plan.originZ }
	return record
end

function M.remove(record: any, services: any): any
	local result = TerrainIO.restore(services, record)
	return {
		summary = string.format(
			"%d Voxel wiederhergestellt, %d inzwischen geändert und behalten",
			result.restored,
			result.kept
		),
	}
end

return M
