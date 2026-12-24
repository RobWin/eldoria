-- Tests for the river, lake and valley modules of the Eldoria tools plugin (plain Luau, runs in Lune).
-- Run: mise exec -- lune run tests/studio-tools/water.test.luau
local process = require("@lune/process")

local River = require("../../tools/studio/eldoria-tools/modules/river")
local Lake = require("../../tools/studio/eldoria-tools/modules/lake")
local Valley = require("../../tools/studio/eldoria-tools/modules/valley")

local S = River.shared
local failures = 0
local function check(label: string, ok: any, detail: any?)
	if ok then
		print("PASS water: " .. label)
	else
		failures += 1
		print("FAIL water: " .. label .. (if detail ~= nil then (" " .. tostring(detail)) else ""))
	end
end

local function raises(fn: () -> any): (boolean, string)
	local ok, err = pcall(fn)
	return not ok, tostring(err)
end

------------------------------------------------------------------------------------------------------------------------
-- Fake Terrain with a liquid channel, 1/255 quantisation, normalisation, alignment and voxel-limit checks.
------------------------------------------------------------------------------------------------------------------------

local ALLOWED = { SolidMaterialIndex = true, SolidOccupancy = true, LiquidOccupancy = true }

local function fakeTerrain(): any
	local T: any = { voxels = {}, writes = 0, reads = 0, maxRegion = 0, failWriteAt = 0 }
	local function key(x: number, y: number, z: number): string
		return x .. "," .. y .. "," .. z
	end
	function T.makeRegion(x0, y0, z0, x1, y1, z1)
		return { x0 = x0, y0 = y0, z0 = z0, x1 = x1, y1 = y1, z1 = z1 }
	end
	local function dims(r: any): (number, number, number)
		for _, v in { r.x0, r.y0, r.z0, r.x1, r.y1, r.z1 } do
			assert(v % 4 == 0, "region is not aligned to the 4-stud grid")
		end
		local nx, ny, nz = (r.x1 - r.x0) // 4, (r.y1 - r.y0) // 4, (r.z1 - r.z0) // 4
		assert(nx * ny * nz <= 4194304, "region above the voxel limit")
		assert(nx > 0 and ny > 0 and nz > 0, "empty region")
		return nx, ny, nz
	end
	function T:ReadVoxelChannels(r: any, res: number, channels: { string })
		assert(res == 4, "resolution must be 4")
		for _, c in channels do
			assert(ALLOWED[c], "channel not allowed: " .. c)
		end
		local nx, ny, nz = dims(r)
		self.reads += 1
		self.maxRegion = math.max(self.maxRegion, nx * ny * nz)
		local mat, occ, liq = {}, {}, {}
		for i = 1, nx do
			mat[i], occ[i], liq[i] = {}, {}, {}
			for j = 1, ny do
				mat[i][j], occ[i][j], liq[i][j] = {}, {}, {}
				for k = 1, nz do
					local v = self.voxels[key(r.x0 // 4 + i - 1, r.y0 // 4 + j - 1, r.z0 // 4 + k - 1)]
					mat[i][j][k] = if v then v[1] else 0
					occ[i][j][k] = if v then v[2] else 0
					liq[i][j][k] = if v then v[3] else 0
				end
			end
		end
		return { SolidMaterialIndex = mat, SolidOccupancy = occ, LiquidOccupancy = liq }
	end
	function T:WriteVoxelChannels(r: any, res: number, data: any)
		assert(res == 4, "resolution must be 4")
		for name in data do
			assert(ALLOWED[name], "channel not allowed: " .. tostring(name))
		end
		local nx, ny, nz = dims(r)
		self.maxRegion = math.max(self.maxRegion, nx * ny * nz)
		self.writes += 1
		if self.failWriteAt > 0 and self.writes == self.failWriteAt then
			error("simulated write failure")
		end
		for i = 1, nx do
			for j = 1, ny do
				for k = 1, nz do
					local m = data.SolidMaterialIndex[i][j][k]
					local o = math.floor(data.SolidOccupancy[i][j][k] * 255 + 0.5) / 255
					local l = math.floor(data.LiquidOccupancy[i][j][k] * 255 + 0.5) / 255
					if o >= 1 then
						l = 0 -- the engine normalises: a full solid voxel holds no liquid
					end
					local kk = key(r.x0 // 4 + i - 1, r.y0 // 4 + j - 1, r.z0 // 4 + k - 1)
					if o == 0 and l == 0 then
						self.voxels[kk] = nil
					else
						self.voxels[kk] = { m, o, l }
					end
				end
			end
		end
	end
	function T:set(x: number, y: number, z: number, m: number, o: number, l: number)
		self.voxels[key(x // 4, y // 4, z // 4)] =
			{ m, math.floor(o * 255 + 0.5) / 255, math.floor(l * 255 + 0.5) / 255 }
	end
	function T:get(x: number, y: number, z: number): (number, number, number)
		local v = self.voxels[key(x // 4, y // 4, z // 4)]
		if v then
			return v[1], v[2], v[3]
		end
		return 0, 0, 0
	end
	-- ground up to g(x, z): Grass on top, custom slot 30 deeper than 12 studs below the surface
	function T:fillGround(x0: number, z0: number, x1: number, z1: number, g: (number, number) -> number)
		for x = x0, x1 - 4, 4 do
			for z = z0, z1 - 4, 4 do
				local top = g(x + 2, z + 2)
				local y = -16
				while y < top do
					self:set(x, y, z, if y < top - 12 then 30 else 2, math.clamp((top - y) / 4, 0, 1), 0)
					y += 4
				end
			end
		end
	end
	function T:dump(): { [string]: string }
		local out = {}
		for k, v in self.voxels do
			out[k] = v[1] .. "/" .. v[2] .. "/" .. v[3]
		end
		return out
	end
	return T
end

local function sameDump(a: any, b: any): (boolean, string?)
	for k, v in a do
		if b[k] ~= v then
			return false, k .. ": " .. v .. " vs " .. tostring(b[k])
		end
	end
	for k, v in b do
		if a[k] ~= v then
			return false, k .. ": " .. tostring(a[k]) .. " vs " .. v
		end
	end
	return true
end

------------------------------------------------------------------------------------------------------------------------
-- Test world: sloping ground (higher at small x, higher at large z), flat-ish with a little hill noise.
------------------------------------------------------------------------------------------------------------------------

local function G(x: number, z: number): number
	return 40 - 0.04 * x + 0.15 * z
end

local X0, Z0, X1, Z1 = -160, -200, 480, 200

local function newWorld(): (any, any)
	local T = fakeTerrain()
	T:fillGround(X0, Z0, X1, Z1, G)
	local services: any =
		{ Terrain = T, Workspace = {}, makeRegion = T.makeRegion, sampleHeight = G, yieldCount = 0 }
	services.yield = function()
		services.yieldCount += 1
	end
	return T, services
end

local riverPath = { { x = 40, y = 0, z = 0 }, { x = 180, y = 0, z = 20 }, { x = 300, y = 0, z = -10 } }
local riverBack = { { x = 300, y = 0, z = -10 }, { x = 180, y = 0, z = 20 }, { x = 40, y = 0, z = 0 } }
local lakePoint = { x = 200, y = 0, z = 80 }

------------------------------------------------------------------------------------------------------------------------
-- 1. Contract and Registry-like rules
------------------------------------------------------------------------------------------------------------------------

local function validate(def: any): { string }
	local errors = {}
	local function bad(m: string)
		table.insert(errors, m)
	end
	if type(def.id) ~= "string" or not string.match(def.id, "^[a-z0-9][a-z0-9_%-]*$") then
		bad("id")
	end
	if type(def.title) ~= "string" or def.title == "" then
		bad("title")
	end
	if def.inputs ~= "point" and def.inputs ~= "path" then
		bad("inputs")
	end
	local seen = {}
	for _, p in def.params do
		if type(p.key) ~= "string" or seen[p.key] or type(p.label) ~= "string" then
			bad("key/label " .. tostring(p.key))
		end
		seen[p.key] = true
		if p.type == "number" then
			if type(p.default) ~= "number" or p.default < p.min or p.default > p.max or p.min > p.max then
				bad("number " .. p.key)
			end
		elseif p.type == "boolean" then
			if type(p.default) ~= "boolean" then
				bad("boolean " .. p.key)
			end
		elseif p.type == "choice" then
			if type(p.options) ~= "table" or table.find(p.options, p.default) == nil then
				bad("choice " .. p.key)
			end
		else
			bad("type " .. p.key)
		end
	end
	for _, fn in { "plan", "apply", "remove" } do
		if type(def[fn]) ~= "function" then
			bad(fn)
		end
	end
	return errors
end

for id, def in { river = River, lake = Lake, valley = Valley } do
	local errors = validate(def)
	check(id .. ": contract valid", #errors == 0, table.concat(errors, ", "))
	check(id .. ": id", def.id == id)
end
check(
	"inputs: river path, lake point, valley path",
	River.inputs == "path" and Lake.inputs == "point" and Valley.inputs == "path"
)
check(
	"river has the shared field",
	type(River.shared) == "table" and Lake.shared == nil and Valley.shared == nil
)
do
	local only = true
	for _, name in S.MATERIAL_NAMES do
		only = only and S.MATERIALS[name] ~= nil
	end
	check(
		"materials: only the verified base slots",
		only and S.MATERIALS.Sand == 6 and S.MATERIALS.Limestone == 21
	)
end

------------------------------------------------------------------------------------------------------------------------
-- 2. Determinism, seed, defaults and clamping
------------------------------------------------------------------------------------------------------------------------

local function signature(plan: any): string
	local parts = { #plan.columns }
	for _, c in plan.columns do
		table.insert(parts, string.format("%d,%d,%.4f,%s", c.cx, c.cz, c.bed, tostring(c.water)))
	end
	return table.concat(parts, ";")
end

do
	local a = River.plan({ seed = 5 }, { path = riverPath }, G)
	local b = River.plan({ seed = 5 }, { path = riverPath }, G)
	local c = River.plan({ seed = 6 }, { path = riverPath }, G)
	check("river: deterministic for a seed", signature(a) == signature(b))
	check("river: another seed changes the plan", signature(a) ~= signature(c))
	local d = River.plan(nil, { path = riverPath }, G)
	check("river: missing params use defaults", #d.columns > 0)
	local e = River.plan({ width = 1e9, depth = -5, maxCut = "x", flow = "bogus" }, { path = riverPath }, G)
	check("river: params are clamped and invalid ones fall back", #e.columns > 0)
	local l1 = Lake.plan({ seed = 3 }, { point = lakePoint }, G)
	local l2 = Lake.plan({ seed = 3 }, { point = lakePoint }, G)
	local l3 = Lake.plan({ seed = 4 }, { point = lakePoint }, G)
	check(
		"lake: deterministic, seed changes the shore",
		signature(l1) == signature(l2) and signature(l1) ~= signature(l3)
	)
	local v1 = Valley.plan({ seed = 3 }, { path = riverPath }, G)
	local v2 = Valley.plan({ seed = 3 }, { path = riverPath }, G)
	local v3 = Valley.plan({ seed = 4 }, { path = riverPath }, G)
	check(
		"valley: deterministic, seed changes the plan",
		signature(v1) == signature(v2) and signature(v1) ~= signature(v3)
	)
end

------------------------------------------------------------------------------------------------------------------------
-- 3. River water level, bed, levees
------------------------------------------------------------------------------------------------------------------------

local function neverRises(plan: any): boolean
	for i = 2, #plan.centre do
		if plan.centre[i].water > plan.centre[i - 1].water + 1e-9 then
			return false
		end
	end
	return true
end

do
	-- clicked from the high end (small x) downhill
	local down = River.plan({ flow = "klickreihenfolge" }, { path = riverPath }, G)
	check("river: water never rises (clicked downhill)", neverRises(down) and not down.reversed)
	-- clicked from the low end uphill: klickreihenfolge keeps the order, the level stays at the low value
	local up = River.plan({ flow = "klickreihenfolge", maxCut = 80 }, { path = riverBack }, G)
	check("river: water never rises (clicked uphill, click order)", neverRises(up) and not up.reversed)
	check("river: uphill click order holds the low level", up.centre[#up.centre].water == up.centre[1].water)
	-- auto starts from the higher end
	local auto = River.plan({ flow = "auto" }, { path = riverBack }, G)
	check("river: auto reverses so the flow starts at the higher end", auto.reversed and neverRises(auto))
	check("river: auto start is the higher end", auto.centre[1].x < auto.centre[#auto.centre].x)
	check(
		"river: auto keeps a downhill click as is",
		not River.plan({ flow = "auto" }, { path = riverPath }, G).reversed
	)
	check("river: auto lets the water fall", auto.centre[1].water > auto.centre[#auto.centre].water)

	local plan = down
	local byKey = {}
	for _, c in plan.columns do
		byKey[S.cellKey(c.cx, c.cz)] = c
	end
	local wetCount, belowOk, levees = 0, true, 0
	for _, c in plan.columns do
		if c.water ~= nil then
			wetCount += 1
			belowOk = belowOk and c.bed <= c.water + 1e-9
			if c.bed > c.ground + 0.5 then
				levees += 0
			end
		elseif c.bed > c.ground + 0.5 then
			levees += 1
		end
	end
	check("river: water columns exist and the bed is below the water", wetCount > 0 and belowOk)
	local deepest = math.huge
	for _, c in plan.columns do
		if c.water ~= nil then
			deepest = math.min(deepest, c.bed - c.water)
		end
	end
	check("river: bed is at most 'depth' below the water", deepest >= -4 - 1e-6 and deepest < -3, deepest)
	check("river: levees raised on low ground", levees > 0, levees)
	-- every neighbour of a water column holds the water: its bed (or untouched ground) reaches the water level
	local holds = true
	local worst = math.huge
	for _, c in plan.columns do
		if c.water ~= nil then
			for _, off in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
				local n = byKey[S.cellKey(c.cx + off[1], c.cz + off[2])]
				local nBed = if n then n.bed else G((c.cx + off[1]) * 4 + 2, (c.cz + off[2]) * 4 + 2)
				local nWater = if n then n.water else nil
				if nWater == nil and nBed < c.water - 1e-6 then
					holds = false
					worst = math.min(worst, nBed - c.water)
				end
			end
		end
	end
	check("river: no water column borders lower dry ground", holds, worst)
end

do
	local fails, msg = raises(function()
		River.plan({ maxCut = 4 }, { path = riverPath }, G)
	end)
	check(
		"river: max cut exceeded -> German error naming the value",
		fails and string.find(msg, "Studs", 1, true) and string.find(msg, "%d+%.%d") ~= nil,
		msg
	)
	local lowOk = pcall(River.plan, { maxCut = 80 }, { path = riverPath }, G)
	check("river: larger max cut succeeds", lowOk)
end

------------------------------------------------------------------------------------------------------------------------
-- 4. Bad input, column cap
------------------------------------------------------------------------------------------------------------------------

do
	local cases = {
		{ "river: no input", River, nil },
		{ "river: one point", River, { path = { { x = 0, y = 0, z = 0 } } } },
		{ "river: NaN point", River, { path = { { x = 0, y = 0, z = 0 }, { x = 0 / 0, y = 0, z = 5 } } } },
		{ "river: identical points", River, { path = { { x = 1, y = 0, z = 1 }, { x = 1, y = 0, z = 1 } } } },
		{ "river: path too short", River, { path = { { x = 0, y = 0, z = 0 }, { x = 3, y = 0, z = 0 } } } },
		{ "valley: point instead of path", Valley, { point = lakePoint } },
		{ "lake: path instead of point", Lake, { path = riverPath } },
		{ "lake: infinite point", Lake, { point = { x = math.huge, y = 0, z = 0 } } },
	}
	for _, case in cases do
		local fails, msg = raises(function()
			case[2].plan({}, case[3], G)
		end)
		check(
			case[1] .. " -> German error",
			fails and string.find(msg, "braucht") ~= nil
				or string.find(msg, "ungültig") ~= nil
				or string.find(msg, "zu kurz") ~= nil
				or string.find(msg, "Länge") ~= nil,
			msg
		)
	end
	local fails, msg = raises(function()
		River.plan({}, { path = riverPath }, function()
			return 0 / 0
		end)
	end)
	check("river: invalid ground height -> error", fails, msg)

	local longPath = { { x = 0, y = 0, z = 0 }, { x = 9000, y = 0, z = 0 } }
	local fails2, msg2 = raises(function()
		River.plan({ width = 60, maxCut = 80 }, { path = longPath }, function()
			return 50
		end)
	end)
	check(
		"river: column cap -> German error",
		fails2 and string.find(msg2, "Zu viele Voxelspalten", 1, true) ~= nil,
		msg2
	)
end

------------------------------------------------------------------------------------------------------------------------
-- 5. Lake and valley shapes
------------------------------------------------------------------------------------------------------------------------

do
	local plan = Lake.plan({}, { point = lakePoint }, G)
	check(
		"lake: has a water level and water columns",
		plan.waterLevel ~= nil and plan.waterMax == plan.waterLevel
	)
	local belowOk, levees, nearbyOk = true, 0, true
	local byKey = {}
	for _, c in plan.columns do
		byKey[S.cellKey(c.cx, c.cz)] = c
	end
	for _, c in plan.columns do
		if c.water ~= nil then
			belowOk = belowOk and c.bed <= c.water + 1e-9
			for _, off in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
				local n = byKey[S.cellKey(c.cx + off[1], c.cz + off[2])]
				local nBed = if n then n.bed else G((c.cx + off[1]) * 4 + 2, (c.cz + off[2]) * 4 + 2)
				if (n == nil or n.water == nil) and nBed < c.water - 1e-6 then
					nearbyOk = false
				end
			end
		elseif c.bed > c.ground + 0.5 then
			levees += 1
		end
	end
	check("lake: bed below water, no leaking shore", belowOk and nearbyOk)
	check("lake: levees on low shore", levees > 0)
	-- level is a percentile of the shore ring, not its minimum
	local ringMin = math.huge
	for n = 0, 47 do
		local a = n / 48 * math.pi * 2
		ringMin = math.min(ringMin, G(lakePoint.x + math.cos(a) * 40, lakePoint.z + math.sin(a) * 40))
	end
	check(
		"lake: level is above the lowest shore point (percentile)",
		plan.waterLevel > ringMin - 0.5 + 0.5,
		plan.waterLevel .. " vs min " .. ringMin
	)
end

do
	local flat = function()
		return 50
	end
	local plan = Valley.plan(
		{ depth = 12, wobble = 0 },
		{ path = { { x = 0, y = 0, z = 0 }, { x = 200, y = 0, z = 0 } } },
		flat
	)
	check("valley: no water", plan.waterMin == math.huge)
	check("valley: floor is ground minus depth", math.abs(plan.bedMin - 38) < 1e-6, plan.bedMin)
	local sides, ok = 0, true
	for _, c in plan.columns do
		ok = ok and c.bed <= c.ground + 1e-9 and c.water == nil
		if c.bed > 38 + 1e-6 and c.bed < 50 - 1e-6 then
			sides += 1
		end
	end
	check("valley: only carves, with sloping sides", ok and sides > 0)
	local vee = Valley.plan(
		{ depth = 12, floorWidth = 2, wobble = 0 },
		{ path = { { x = 0, y = 0, z = 0 }, { x = 200, y = 0, z = 0 } } },
		flat
	)
	local function floorColumns(pl: any): number
		local n = 0
		for _, c in pl.columns do
			if math.abs(c.bed - 38) < 1e-6 then
				n += 1
			end
		end
		return n
	end
	check("valley: narrow floor makes a V (fewer floor columns)", floorColumns(vee) < floorColumns(plan))
end

------------------------------------------------------------------------------------------------------------------------
-- 6. Apply / remove on the fake terrain
------------------------------------------------------------------------------------------------------------------------

-- one flat pool: water from the ground g up to `level` in the 4-stud columns of the rectangle
local function addPool(
	T: any,
	g: (number, number) -> number,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	level: number
)
	for x = x0, x1 - 4, 4 do
		for z = z0, z1 - 4, 4 do
			local y = math.floor(g(x + 2, z + 2) / 4) * 4
			while y < level do
				local m, s = T:get(x, y, z)
				T:set(x, y, z, m, s, math.min(1 - s, (level - y) / 4))
				y += 4
			end
		end
	end
end

local cases = {
	{ "river", River, { seed = 11 }, { path = riverPath } },
	{ "lake", Lake, { seed = 11 }, { point = lakePoint } },
	{ "valley", Valley, { seed = 11, depth = 10 }, { path = riverPath } },
}

for _, case in cases do
	local name, def, params, input = case[1], case[2], case[3], case[4]
	local T, services = newWorld()
	addPool(T, G, -120, -80, 150, 190, 80) -- one flat pool far outside every footprint
	local before = T:dump()
	local plan = def.plan(params, input, G)
	local planBefore = signature(plan)
	local record = def.apply(plan, services)
	check(
		name .. ": apply returns a record with a German summary",
		type(record) == "table"
			and type(record.summary) == "string"
			and string.find(record.summary, "Voxel") ~= nil,
		record.summary
	)
	check(name .. ": plan is not modified by apply", planBefore == signature(plan))
	check(name .. ": terrain changed", not sameDump(before, T:dump()))
	check(name .. ": regions stay within the chunk target", T.maxRegion <= 250000, T.maxRegion)
	check(name .. ": yield called between chunks", services.yieldCount >= #record.chunks)
	-- custom slot 30 sits deeper than 12 studs below the surface: where it survived, it is unchanged
	local customBefore, customAfter = 0, 0
	local afterDump = T:dump()
	for k, v in before do
		if string.sub(v, 1, 3) == "30/" then
			customBefore += 1
			if string.sub(afterDump[k] or "", 1, 3) == "30/" then
				customAfter += 1
			end
		end
	end
	check(
		name .. ": custom material slots survive outside the cut",
		customAfter > customBefore * 0.7,
		customAfter .. "/" .. customBefore
	)
	-- no full solid voxel holds liquid (normalised)
	local normalised = true
	for _, v in T.voxels do
		if v[2] >= 1 and v[3] > 0 then
			normalised = false
		end
	end
	check(name .. ": solid voxels hold no liquid", normalised)
	if name ~= "valley" then
		local c = plan.columns[math.floor(#plan.columns / 2)]
		local sample = nil
		for _, col in plan.columns do
			if col.water ~= nil and col.bed < col.water - 2 then
				sample = col
				break
			end
		end
		local wet = false
		if sample then
			local y = math.floor((sample.water - 1) / 4) * 4
			local _, s, l = T:get(sample.cx * 4, y, sample.cz * 4)
			wet = l > 0 and s == 0 or l > 0
			c = sample
		end
		check(name .. ": water voxels exist above the bed", sample ~= nil and wet, c and c.cx)
	end
	local result = def.remove(record, services)
	local same, why = sameDump(before, T:dump())
	check(name .. ": remove restores the terrain exactly (custom slot and old water included)", same, why)
	check(
		name .. ": remove summary",
		string.match(result.summary, "^%d+ Voxel zurückgesetzt, 0 behalten %(danach verändert%)$") ~= nil,
		result.summary
	)
end

-- many small chunks: same result as one big one
do
	local T1, s1 = newWorld()
	local T2, s2 = newWorld()
	local plan = River.plan({ seed = 2 }, { path = riverPath }, G)
	River.apply(plan, s1)
	local old = S.CHUNK_VOXELS
	S.CHUNK_VOXELS = 1500
	local record = River.apply(plan, s2)
	S.CHUNK_VOXELS = old
	check("river: small chunks give the same terrain", sameDump(T1:dump(), T2:dump()))
	check("river: small chunks are really several", #record.chunks > 5, #record.chunks)
	check("river: small chunk regions stay small", T2.maxRegion <= 4000, T2.maxRegion)
end

-- a later edit survives remove
do
	local T, services = newWorld()
	local before = T:dump()
	local plan = Lake.plan({}, { point = lakePoint }, G)
	local record = Lake.apply(plan, services)
	local chunk = record.chunks[1]
	local n = math.floor(#chunk.key / 2)
	local per = chunk.ny * chunk.nz
	local rest = chunk.key[n] - 1
	local i = rest // per
	rest -= i * per
	local j = rest // chunk.nz
	local k = rest - j * chunk.nz
	local x, y, z = chunk.minX + i * 4, chunk.minY + j * 4, chunk.minZ + k * 4
	T:set(x, y, z, 14, 0.5, 0) -- the user paints something else here
	local edited = T:dump()
	local result = Lake.remove(record, services)
	local after = T:dump()
	check(
		"remove: later edit is kept",
		after[x .. "," .. y .. "," .. z] == edited[x .. "," .. y .. "," .. z]
			or after[(x // 4) .. "," .. (y // 4) .. "," .. (z // 4)]
				== edited[(x // 4) .. "," .. (y // 4) .. "," .. (z // 4)]
	)
	check(
		"remove: summary counts the kept voxel",
		string.match(result.summary, "^%d+ Voxel zurückgesetzt, 1 behalten") ~= nil,
		result.summary
	)
	-- everything else is restored
	local diffs = 0
	for key, v in before do
		if after[key] ~= v then
			diffs += 1
		end
	end
	for key in after do
		if before[key] == nil then
			diffs += 1
		end
	end
	check("remove: only the edited voxel differs from the original", diffs == 1, diffs)
end

-- a failing write rolls everything back
do
	local T, services = newWorld()
	addPool(T, G, -120, -80, 150, 190, 80)
	local before = T:dump()
	local plan = River.plan({ seed = 4 }, { path = riverPath }, G)
	local old = S.CHUNK_VOXELS
	S.CHUNK_VOXELS = 1500
	T.failWriteAt = T.writes + 4
	local fails, msg = raises(function()
		River.apply(plan, services)
	end)
	S.CHUNK_VOXELS = old
	check(
		"river: failing write raises the error",
		fails and string.find(msg, "simulated write failure", 1, true) ~= nil,
		msg
	)
	local same, why = sameDump(before, T:dump())
	check("river: failing write leaves the terrain as it was", same, why)
	check("river: the failure happened after real writes", T.writes >= T.failWriteAt, T.writes)
end

------------------------------------------------------------------------------------------------------------------------
-- 7. Acceptance-review regressions: existing water, fill limits, edge taper, containment
------------------------------------------------------------------------------------------------------------------------

-- sampleHeight that reads the voxel terrain: the top of the solid (the lakebed under water, like a raycast would give)
local function topOf(T: any): (number, number) -> number
	return function(x: number, z: number): number
		local y = 300
		while y > -16 do
			local _, s = T:get(x, y, z)
			if s > 0.04 then
				return y + s * 4
			end
			y -= 4
		end
		return -16
	end
end

local function worldOf(
	g: (number, number) -> number,
	x0: number,
	z0: number,
	x1: number,
	z1: number
): (any, any)
	local T = fakeTerrain()
	T:fillGround(x0, z0, x1, z1, g)
	local services: any = { Terrain = T, Workspace = {}, makeRegion = T.makeRegion, sampleHeight = g }
	services.yield = function() end
	return T, services
end

local function columnDump(dump: any, cx: number, cz: number): string
	local parts = {}
	for cy = -4, 80 do
		table.insert(parts, dump[cx .. "," .. cy .. "," .. cz] or "-")
	end
	return table.concat(parts, "|")
end

local function hasLiquid(dump: any, cx: number, cz: number): boolean
	for cy = -4, 80 do
		local v = dump[cx .. "," .. cy .. "," .. cz]
		if v ~= nil and tonumber(string.match(v, "/[^/]*/(.*)$")) :: number > 0 then
			return true
		end
	end
	return false
end

local function liquidVoxels(T: any): number
	local n = 0
	for _, v in T.voxels do
		if v[3] > 0 then
			n += 1
		end
	end
	return n
end

-- A: a river joining an existing matched lake keeps the lake, adjusts its levels, restores exactly, rolls back
do
	local T, services = newWorld()
	local lakePlan = Lake.plan({}, { point = lakePoint }, G)
	Lake.apply(lakePlan, services)
	local afterLake = T:dump()
	local waterAfterLake = liquidVoxels(T)
	-- as in the plugin shell: only newSampler, no sampleHeight
	local sample = topOf(T)
	services.sampleHeight = nil
	services.newSampler = function()
		return topOf(T)
	end
	local through =
		{ path = { { x = 120, y = 0, z = 130 }, { x = 200, y = 0, z = 80 }, { x = 280, y = 0, z = 30 } } }
	local plan = River.plan({ wobble = 0 }, through, sample)
	local ok, record = pcall(River.apply, plan, services)
	check("river into a lake: apply succeeds", ok, record)
	if ok then
		check(
			"river into a lake: summary says the levels were adjusted",
			string.find(record.summary, "angepasst", 1, true) ~= nil,
			record.summary
		)
		local after = T:dump()
		local intact = true
		for _, c in lakePlan.columns do
			if
				c.water ~= nil
				and hasLiquid(afterLake, c.cx, c.cz)
				and columnDump(afterLake, c.cx, c.cz) ~= columnDump(after, c.cx, c.cz)
			then
				intact = false
			end
		end
		check("river into a lake: the lake's water columns are untouched (not drained)", intact)
		check("river into a lake: the river adds water", liquidVoxels(T) > waterAfterLake)
		local lowest = math.huge
		for _, c in ipairs(plan.centre) do
			lowest = math.min(lowest, c.water)
		end
		check(
			"river into a lake: the unadjusted plan was dragged below the lake",
			lowest < lakePlan.waterLevel - 1
		)
		-- the river water in the rebuilt record never lies below the lake downstream
		local lowestWet = math.huge
		for _, chunk in record.chunks do
			for n = 1, #chunk.key do
				if chunk.newLiq[n] > 0 and chunk.newOcc[n] < 1 then
					local per = chunk.ny * chunk.nz
					local rest = chunk.key[n] - 1
					local i = rest // per
					rest -= i * per
					local j = rest // chunk.nz
					lowestWet = math.min(lowestWet, chunk.minY + j * 4)
				end
			end
		end
		check(
			"river into a lake: no river water far below the lake level",
			lowestWet >= lakePlan.waterLevel - 12 - 4,
			lowestWet
		)
		River.remove(record, services)
		local same, why = sameDump(afterLake, T:dump())
		check("river into a lake: remove restores the lake terrain exactly", same, why)
	end
	-- a failing write rolls the river back, the lake stays
	local plan2 = River.plan({ wobble = 0 }, through, sample)
	local old = S.CHUNK_VOXELS
	S.CHUNK_VOXELS = 3000
	T.failWriteAt = T.writes + 3
	local fails, msg = raises(function()
		River.apply(plan2, services)
	end)
	S.CHUNK_VOXELS = old
	check(
		"river into a lake: failing write raises",
		fails and string.find(msg, "simulated", 1, true) ~= nil,
		msg
	)
	local same, why = sameDump(afterLake, T:dump())
	check("river into a lake: failing write rolls back exactly", same, why)
end

-- default lake and river on flat and gently sloped ground: one level lake must not read as a rising level
for _, slope in { 0, 0.03, 0.08 } do
	local ground = function(x: number, _z: number): number
		return 60 - slope * x
	end
	local T = fakeTerrain()
	T:fillGround(X0, Z0, X1, Z1, ground)
	local services: any = { Terrain = T, Workspace = {}, makeRegion = T.makeRegion }
	services.newSampler = function()
		return topOf(T)
	end
	Lake.apply(Lake.plan({}, { point = lakePoint }, ground), services)
	local through = { path = { { x = 40, y = 0, z = 80 }, { x = 200, y = 0, z = 80 } } }
	local ok, result = pcall(River.apply, River.plan({}, through, topOf(T)), services)
	check("default river joins default lake, slope " .. slope, ok, result)
end

-- valley / lake over existing water are refused without any write
do
	local T, services = newWorld()
	Lake.apply(Lake.plan({}, { point = lakePoint }, G), services)
	services.sampleHeight = topOf(T)
	local before, writes = T:dump(), T.writes
	local through =
		{ path = { { x = 120, y = 0, z = 130 }, { x = 200, y = 0, z = 80 }, { x = 280, y = 0, z = 30 } } }
	local fails, msg = raises(function()
		Valley.apply(Valley.plan({}, through, services.sampleHeight), services)
	end)
	check(
		"valley over a lake: refused with a German error",
		fails and string.find(msg, "Wasser", 1, true) ~= nil,
		msg
	)
	local fails2, msg2 = raises(function()
		Lake.apply(Lake.plan({}, { point = { x = 215, y = 0, z = 80 } }, services.sampleHeight), services)
	end)
	check(
		"lake over a lake: refused with a German error",
		fails2 and string.find(msg2, "Wasser", 1, true) ~= nil,
		msg2
	)
	check("refused plans write nothing", T.writes == writes and sameDump(before, T:dump()))
	local T2, s2 = newWorld()
	addPool(T2, G, 190, 214, 60, 84, 60) -- a pool next to the lake spot
	local fails3, msg3 = raises(function()
		Lake.apply(Lake.plan({}, { point = lakePoint }, G), s2)
	end)
	check(
		"lake touching an existing pool: refused",
		fails3 and string.find(msg3, "Wasser", 1, true) ~= nil,
		msg3
	)
end

-- D: a pool behind a ridge next to a river bank: the bank cut would drain it
do
	local ridge = function(_x: number, z: number): number
		return if z >= 20 and z < 24 then 51 else 42
	end
	local riverFlat = { path = { { x = -100, y = 0, z = 0 }, { x = 100, y = 0, z = 0 } } }
	local function run(withPool: boolean): (boolean, any, any, any)
		local T, services = worldOf(ridge, -260, -100, 260, 100)
		if withPool then
			addPool(T, ridge, -40, 40, 24, 40, 50) -- level 50 behind the ridge at 51
		end
		services.sampleHeight = topOf(T)
		local before, writes = T:dump(), T.writes
		local plan = River.plan({ wobble = 0, bankSlope = 0.7 }, riverFlat, services.sampleHeight)
		local ok, err = pcall(River.apply, plan, services)
		return ok, err, T, { before = before, writes = writes, plan = plan }
	end
	local okDry, errDry = run(false)
	check("ridge without a pool: the river is fine", okDry, errDry)
	local ok, err, T, info = run(true)
	check(
		"pool behind a ridge at the river bank: refused (water would leak)",
		not ok and string.find(tostring(err), "auslaufen", 1, true) ~= nil,
		err
	)
	check("pool behind a ridge: nothing written", T.writes == info.writes and sameDump(info.before, T:dump()))
	check(
		"pool behind a ridge: river level is 40",
		math.abs(info.plan.waterMax - 40) < 0.05,
		info.plan.waterMax
	)
end

-- B: raised beds are filled solid down to the real ground, a too-deep hollow is refused, empty columns refused
do
	local flat = function()
		return 50
	end
	local inRect = function(x: number, z: number): boolean
		return x >= 236 and x < 252 and z >= 72 and z < 88
	end
	local function build(realGround: number?): (any, any)
		local T, services = worldOf(function(x, z)
			if realGround ~= nil and inRect(x, z) then
				return realGround
			end
			return 50
		end, -40, -40, 400, 200)
		services.sampleHeight = flat -- the plan believes in flat ground at 50
		return T, services
	end
	local T, services = build(44)
	local plan = Lake.plan({}, { point = lakePoint }, flat)
	local record = Lake.apply(plan, services)
	local solidOk, checked = true, 0
	for _, c in plan.columns do
		if c.water == nil and c.bed > c.ground + 0.25 and inRect(c.cx * 4 + 2, c.cz * 4 + 2) then
			checked += 1
			for y = 44, math.floor(c.bed / 4) * 4 - 4, 4 do
				local _, s = T:get(c.cx * 4, y, c.cz * 4)
				solidOk = solidOk and s >= 1
			end
		end
	end
	check("levee over a hollow: solid all the way down to the real ground", solidOk and checked > 0, checked)
	Lake.remove(record, services)
	local T0 = build(44)
	check("levee over a hollow: remove restores exactly", sameDump(T0:dump(), T:dump()))
	for name, realGround in { ["too-deep hollow"] = 8, ["empty columns"] = -100 } do
		local T3, s3 = build(realGround)
		local before, writes = T3:dump(), T3.writes
		local fails, msg = raises(function()
			Lake.apply(Lake.plan({}, { point = lakePoint }, flat), s3)
		end)
		check(
			"levee over a " .. name .. ": refused before any write",
			fails and string.find(msg, "aufgeschüttet", 1, true) ~= nil and T3.writes == writes,
			msg
		)
		check("levee over a " .. name .. ": terrain unchanged", sameDump(before, T3:dump()))
	end
end

-- B: thin terrain (a shell 8 studs thick, nothing below): no deep fill
do
	local function shellWorld(): (any, any)
		local T = fakeTerrain()
		for x = X0, X1 - 4, 4 do
			for z = Z0, Z1 - 4, 4 do
				local top = G(x + 2, z + 2)
				local y = math.floor((top - 8) / 4) * 4
				while y < top do
					T:set(x, y, z, 2, math.clamp((top - y) / 4, 0, 1), 0)
					y += 4
				end
			end
		end
		return T, { Terrain = T, Workspace = {}, makeRegion = T.makeRegion, sampleHeight = G }
	end
	for _, case in
		{
			{ "river", River, {}, { path = riverPath } },
			{ "lake", Lake, {}, { point = lakePoint } },
			{ "valley", Valley, { depth = 10 }, { path = riverPath } },
		}
	do
		local T, services = shellWorld()
		local before = T:dump()
		local plan = case[2].plan(case[3], case[4], G)
		local ok, err = pcall(case[2].apply, plan, services)
		check(case[1] .. ": thin terrain is accepted", ok, err)
		local lowest = math.huge
		local after = T:dump()
		for key, v in after do
			if before[key] ~= v then
				lowest = math.min(lowest, tonumber(string.match(key, ",(-?%d+),")) :: number * 4)
			end
		end
		check(
			case[1] .. ": no deep fill on thin terrain (lowest change within the bed layer)",
			lowest >= plan.bedMin - 8 - 4,
			lowest .. " vs bed " .. plan.bedMin
		)
	end
end

-- C: no cliffs at the footprint edge on cross slopes (all three tools), and the default configs succeed
local crossResults: { string } = {}
for _, s in { 0, 0.1, 0.2, 0.3, 0.5 } do
	local g = function(_x: number, z: number): number
		return 60 + s * z
	end
	local line = { path = { { x = 0, y = 0, z = 0 }, { x = 160, y = 0, z = 0 } } }
	local tools = {
		{ "river", River, line },
		{ "lake", Lake, { point = { x = 80, y = 0, z = 0 } } },
		{ "valley", Valley, line },
	}
	for _, t in tools do
		local name, def = t[1], t[2]
		local T, services = worldOf(g, -120, -140, 280, 140)
		local before = T:dump()
		local ok, plan = pcall(def.plan, {}, t[3], g)
		local applied, err = false, plan
		if ok then
			applied, err = pcall(def.apply, plan, services)
		end
		table.insert(crossResults, string.format("%s@%.1f=%s", name, s, if applied then "ok" else "refused"))
		if s <= 0.3 then
			check(name .. ": default params succeed at cross slope " .. s, applied, err)
		end
		if ok and s <= 0.3 then
			local byKey = {}
			for _, c in plan.columns do
				byKey[S.cellKey(c.cx, c.cz)] = c
			end
			local worst = 0
			for _, c in plan.columns do
				for _, off in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
					if byKey[S.cellKey(c.cx + off[1], c.cz + off[2])] == nil then
						local n = g((c.cx + off[1]) * 4 + 2, (c.cz + off[2]) * 4 + 2)
						worst = math.max(worst, math.abs(c.bed - n))
					end
				end
			end
			check(name .. ": no cliff at the footprint edge, cross slope " .. s, worst <= 6, worst)
		end
		if applied and s <= 0.3 then
			def.remove(err, services)
			check(name .. ": exact restore at cross slope " .. s, sameDump(before, T:dump()))
		end
	end
end
print("cross-slope results: " .. table.concat(crossResults, " "))

-- fake terrain really enforces its rules (so the tests above mean something)
do
	local T = fakeTerrain()
	local bad1 = raises(function()
		T:ReadVoxelChannels(T.makeRegion(1, 0, 0, 5, 4, 4), 4, { "SolidOccupancy" })
	end)
	local bad2 = raises(function()
		T:ReadVoxelChannels(T.makeRegion(0, 0, 0, 4096, 4096, 4096), 4, { "SolidOccupancy" })
	end)
	local bad3 = raises(function()
		T:ReadVoxelChannels(T.makeRegion(0, 0, 0, 4, 4, 4), 4, { "SolidMaterial" })
	end)
	check("fake terrain: rejects misalignment, voxel limit and SolidMaterial", bad1 and bad2 and bad3)
end

if failures > 0 then
	print(failures .. " check(s) failed")
	process.exit(1)
end
print("water tests passed")
