--!strict
-- Modul "See": a lake of Roblox Terrain water in a bowl around one clicked point.
-- Shared planning and voxel code lives in river.luau (field `shared`).
-- Existing water touching the lake is refused. Removing tools out of order (e.g. an older levee under newer water)
-- is not protected: remove the newest first.

local River = require("./river")
local S = River.shared

local MAX_COLUMNS = S.MAX_COLUMNS
local V = S.VOXEL
local RING = 48

local M: any = {}
M.id = "lake"
M.title = "See"
M.inputs = "point"
M.params = {
	S.num("seed", "Seed", 7, 0, 99999),
	S.num("radius", "Radius (Studs)", 40, 12, 150),
	S.num("depth", "Tiefe (Studs)", 5, 1, 20),
	S.num("shoreNoise", "Uferunruhe (0–0.5)", 0.25, 0, 0.5),
	S.num("leveeWidth", "Deichbreite (Studs)", 8, 0, 24),
	S.num("bankSlope", "Uferneigung (Höhe pro Stud)", 0.7, 0.2, 3),
	S.materialParam("bedMaterial", "Seebett-Material", "Sand"),
}

function M.plan(params: any, input: any, sampleHeight: (number, number) -> number): any
	local p = S.resolve(M.params, params)
	local pt = S.readPoint(input, "Der See")
	local _, plane = S.noiser(p.seed)
	-- shore radius per angle: seeded noise on a circle, so it is continuous all the way round
	local function shore(angle: number): number
		local f = math.clamp(plane(math.cos(angle) * 1.1, math.sin(angle) * 1.1) * 2, -1, 1)
		return p.radius * (1 + p.shoreNoise * f)
	end
	local ring, ringMax = {}, -math.huge
	for n = 0, RING - 1 do
		local a = n / RING * math.pi * 2
		local r = shore(a)
		local g = sampleHeight(pt.x + math.cos(a) * r, pt.z + math.sin(a) * r)
		if not S.finite(g) then
			S.fail("Die Geländehöhe an einer Stelle ist ungültig.")
		end
		ring[n + 1] = g
		ringMax = math.max(ringMax, g)
	end
	table.sort(ring)
	-- ~15th percentile of the shore ring (not the minimum, so one dip does not drain the whole lake), a little lower
	local level = ring[math.max(1, math.ceil(RING * 0.15))] - 0.5
	local rMax = p.radius * (1 + p.shoreNoise)
	-- the reach holds the high bank (cut) and the levee falling from level + 1 down to the lowest shore ground
	local extra = math.clamp(math.max(ringMax - level, level + 1 - ring[1]) / p.bankSlope + 8, 8, 120)
	local reach = rMax + p.leveeWidth + extra
	local k = math.max(p.bankSlope, 1)
	local columns = {}
	local c0x, c0z = math.floor(pt.x / V), math.floor(pt.z / V)
	local span = math.ceil(reach / V) + 1
	for cx = c0x - span, c0x + span do
		for cz = c0z - span, c0z + span do
			local dx, dz = cx * V + V / 2 - pt.x, cz * V + V / 2 - pt.z
			local dist = math.sqrt(dx * dx + dz * dz)
			if dist <= reach then
				local g = S.groundAt(sampleHeight, cx, cz)
				local r = shore(math.atan2(dz, dx))
				local bed, water
				if dist <= r then
					local u = dist / r
					bed, water = level - p.depth * (1 - u * u), level
				else
					bed = S.outsideBed(dist - r, level, p.bankSlope, p.leveeWidth, g)
				end
				bed = S.taper(bed, g, (reach - dist) * k, water ~= nil)
				S.keep(columns, cx, cz, bed, water, g)
				if #columns > MAX_COLUMNS then
					S.tooMany(#columns)
				end
			end
		end
	end
	local plan = S.stats(columns)
	plan.kind, plan.seed, plan.material, plan.liquid = "lake", p.seed, p.bedMaterial, "set"
	plan.columns, plan.waterLevel, plan.centre = columns, level, { x = pt.x, z = pt.z }
	return plan
end

function M.apply(plan: any, services: any): any
	return S.apply(plan, services, "See")
end

function M.remove(record: any, services: any): any
	return S.remove(record, services, "See")
end

return M
