--!strict
-- Modul "Tal": a dry trough (U or V shaped) carved along a clicked path; no water.
-- Shared planning and voxel code lives in river.luau (field `shared`).
-- Existing water touching the valley is refused. Removing tools out of order (e.g. an older levee under newer water)
-- is not protected: remove the newest first.

local River = require("./river")
local S = River.shared

local MAX_COLUMNS = S.MAX_COLUMNS

local M: any = {}
M.id = "valley"
M.title = "Tal"
M.inputs = "path"
M.params = {
	S.num("seed", "Seed", 7, 0, 99999),
	S.num("floorWidth", "Talsohle (Studs, klein = V-Tal)", 40, 2, 160),
	S.num("depth", "Tiefe unter Gelände (Studs)", 28, 2, 120),
	S.num("sideSlope", "Hangneigung (Höhe pro Stud)", 0.6, 0.3, 3),
	S.num("wobble", "Windung (Studs)", 12, 0, 40),
	S.materialParam("floorMaterial", "Talsohle-Material", "Grass"),
}

function M.plan(params: any, input: any, sampleHeight: (number, number) -> number): any
	local p = S.resolve(M.params, params)
	local path = S.readPath(input, "Das Tal")
	local pts = S.centreLine(path, p.seed, p.wobble)
	local ground = {}
	for i, pt in pts do
		local g = sampleHeight(pt.x, pt.z)
		if not S.finite(g) then
			S.fail("Die Geländehöhe an einer Stelle ist ungültig.")
		end
		ground[i] = g
	end
	-- the floor follows the smoothed centre-line ground (about 40 studs window) minus the depth
	local smooth = S.smooth(ground, 10)
	local centre = {}
	for i, pt in pts do
		centre[i] = { x = pt.x, z = pt.z, ground = ground[i], floor = smooth[i] - p.depth }
	end
	local half = p.floorWidth / 2
	local reach = math.min(240, half + (p.depth + 24) / p.sideSlope)
	local columns = {}
	for _, e in S.nearest(centre, reach, MAX_COLUMNS * 3) do
		local a, b = centre[e.i], centre[e.i + 1]
		local floor = a.floor + (b.floor - a.floor) * e.t
		local g = S.groundAt(sampleHeight, e.cx, e.cz)
		local d = math.sqrt(e.d2)
		local bed = if d <= half then floor else floor + (d - half) * p.sideSlope
		bed = S.taper(math.min(g, bed), g, (reach - d) * math.max(p.sideSlope, 1), false)
		S.keep(columns, e.cx, e.cz, bed, nil, g) -- only ever carves
	end
	if #columns > MAX_COLUMNS then
		S.tooMany(#columns)
	end
	local plan = S.stats(columns)
	plan.kind, plan.seed, plan.material, plan.liquid = "valley", p.seed, p.floorMaterial, "keep"
	plan.columns, plan.centre = columns, centre
	return plan
end

function M.apply(plan: any, services: any): any
	return S.apply(plan, services, "Tal")
end

function M.remove(record: any, services: any): any
	return S.remove(record, services, "Tal")
end

return M
