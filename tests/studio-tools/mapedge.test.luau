-- Standalone test for the mapedge Studio tool: lune run tests/studio-tools/mapedge.test.luau
-- Runs the real module against a fake Terrain/Workspace/ServerStorage (sparse voxel dictionaries).
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")

local mapedge = luau.load(fs.readFile("tools/studio/eldoria-tools/modules/mapedge.luau"), {
	debugName = "mapedge",
	injectGlobals = true,
})()

local function check(cond, msg)
	if not cond then
		error(msg or "assertion failed", 2)
	end
end

-- Fake Roblox datatypes ---------------------------------------------------------------------------------------
local function vec(x, y, z)
	return { X = x, Y = y, Z = z }
end
local Vector3 = { new = vec }
local Vector3int16 = { new = vec }
local Region3 = {
	new = function(a, b)
		return { Min = a, Max = b }
	end,
}
local Region3int16 = Region3

local methods = {}
local function newInstance(class)
	local self = { ClassName = class, Name = class, _children = {}, _attrs = {} }
	local parent = nil
	return setmetatable(self, {
		__index = function(_, k)
			if k == "Parent" then
				return parent
			end
			return methods[k]
		end,
		__newindex = function(t, k, v)
			if k ~= "Parent" then
				rawset(t, k, v)
				return
			end
			if parent then
				table.remove(parent._children, table.find(parent._children, t))
			end
			parent = v
			if v then
				table.insert(v._children, t)
			end
		end,
	})
end
function methods.FindFirstChild(self, name)
	for _, c in self._children do
		if c.Name == name then
			return c
		end
	end
	return nil
end
function methods.GetChildren(self)
	return table.clone(self._children)
end
function methods.Destroy(self)
	self.Parent = nil
end
function methods.SetAttribute(self, k, v)
	self._attrs[k] = v
end
function methods.GetAttribute(self, k)
	return self._attrs[k]
end

-- Fake Terrain: three sparse channels keyed by cell, Studio-like Read/Write/Copy/Paste ------------------------
local DEFAULT = { m = 1, s = 0, l = 0 }
local function key(x, y, z)
	return ((x + 2048) * 4096 + (y + 2048)) * 4096 + (z + 2048)
end
local function decode(k)
	return k // (4096 * 4096) - 2048, (k // 4096) % 4096 - 2048, k % 4096 - 2048
end
local CHANNELS = { SolidMaterialIndex = "m", SolidOccupancy = "s", LiquidOccupancy = "l" }

local function newTerrain()
	local t = { m = {}, s = {}, l = {}, writes = 0, failOnWrite = nil }
	local function readArrays(c0, n)
		local out =
			{ SolidMaterialIndex = {}, SolidOccupancy = {}, LiquidOccupancy = {}, Size = vec(n.X, n.Y, n.Z) }
		for name, ch in CHANNELS do
			local a = {}
			for i = 1, n.X do
				a[i] = {}
				for j = 1, n.Y do
					local row = table.create(n.Z)
					for k = 1, n.Z do
						row[k] = t[ch][key(c0.X + i - 1, c0.Y + j - 1, c0.Z + k - 1)] or DEFAULT[ch]
					end
					a[i][j] = row
				end
			end
			out[name] = a
		end
		return out
	end
	local function store(c0, n, data)
		for name, ch in CHANNELS do
			for i = 1, n.X do
				for j = 1, n.Y do
					for k = 1, n.Z do
						local v, kk = data[name][i][j][k], key(c0.X + i - 1, c0.Y + j - 1, c0.Z + k - 1)
						if v ~= DEFAULT[ch] or t[ch][kk] ~= nil then
							t[ch][kk] = v
						end
					end
				end
			end
		end
	end
	local function sizeOf(r)
		return vec(r.Max.X - r.Min.X + 1, r.Max.Y - r.Min.Y + 1, r.Max.Z - r.Min.Z + 1)
	end
	function t.CopyRegion(_, r)
		local region = newInstance("TerrainRegion")
		region.SizeInCells = sizeOf(r)
		region.data = readArrays(r.Min, region.SizeInCells)
		return region
	end
	function t.PasteRegion(_, region, corner, _)
		store(corner, region.SizeInCells, region.data)
	end
	function t.ReadVoxelChannels(_, r, res, channels)
		check(res == 4)
		for _, c in channels do
			check(CHANNELS[c], "Unknown channel id " .. c)
		end
		local c0 = vec(r.Min.X / 4, r.Min.Y / 4, r.Min.Z / 4)
		return readArrays(c0, vec((r.Max.X - r.Min.X) / 4, (r.Max.Y - r.Min.Y) / 4, (r.Max.Z - r.Min.Z) / 4))
	end
	function t.WriteVoxelChannels(_, r, _, data)
		for name in data do
			check(CHANNELS[name], `Unknown channel id '{name}'`)
		end
		t.writes += 1
		if t.failOnWrite and t.writes >= t.failOnWrite then
			error("simulated write failure")
		end
		local c0 = vec(r.Min.X / 4, r.Min.Y / 4, r.Min.Z / 4)
		store(c0, vec((r.Max.X - r.Min.X) / 4, (r.Max.Y - r.Min.Y) / 4, (r.Max.Z - r.Min.Z) / 4), data)
	end
	return t
end

local function setCell(t, x, y, z, m, s, l)
	t.m[key(x, y, z)], t.s[key(x, y, z)], t.l[key(x, y, z)] = m, s, l
end
local function getCell(t, x, y, z)
	local k = key(x, y, z)
	return t.m[k] or 1, t.s[k] or 0, t.l[k] or 0
end
local function forEachCell(t, fn)
	local seen = {}
	for _, ch in { "m", "s", "l" } do
		for k in t[ch] do
			if not seen[k] then
				seen[k] = true
				local x, y, z = decode(k)
				fn(x, y, z, t.m[k] or 1, t.s[k] or 0, t.l[k] or 0)
			end
		end
	end
end
-- Effective content (default cells ignored) as a string map, for exact before/after comparison.
local function snapshot(t)
	local out = {}
	forEachCell(t, function(x, y, z, m, s, l)
		if m ~= 1 or s ~= 0 or l ~= 0 then
			out[key(x, y, z)] = `{m},{s},{l}`
		end
	end)
	return out
end
local function sameSnapshot(a, b)
	for k, v in a do
		if b[k] ~= v then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function newServices()
	local workspace, storage = newInstance("Workspace"), newInstance("ServerStorage")
	return {
		Terrain = newTerrain(),
		Workspace = workspace,
		ServerStorage = storage,
		Instance = { new = newInstance },
		Vector3 = Vector3,
		Vector3int16 = Vector3int16,
		Region3 = Region3,
		Region3int16 = Region3int16,
	}
end

-- Test harness -----------------------------------------------------------------------------------------------
local failures, total = 0, 0
local function test(name, fn)
	total += 1
	local t0 = os.clock()
	local ok, err = pcall(fn)
	print(
		`{ok and "PASS" or "FAIL"} ({string.format("%.1f", os.clock() - t0)}s) {name}{ok and "" or ": " .. tostring(
			err
		)}`
	)
	if not ok then
		failures += 1
	end
end

local function deepEqual(a, b)
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for k, v in a do
		if not deepEqual(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local GROUND = 50
local function flat()
	return GROUND
end
local function area(x0, z0, x1, z1)
	return { area = { min = { x = x0, y = GROUND, z = z0 }, max = { x = x1, y = GROUND, z = z1 } } }
end
-- Small scenario: 256x256 rect, narrow ring; E mountain, S sea, N and W none.
local SMALL =
	{ norden = "Kein", osten = "Gebirge", sueden = "Meer", westen = "Kein", breite = 256, berghoehe = 96 }
local function smallHeight(x, z)
	if z > 270 and z < 400 and x > 40 and x < 200 then
		return 300 -- pre-existing hill inside the sea strip
	end
	return GROUND
end
local function smallPlan(overrides)
	local p = table.clone(SMALL)
	for k, v in overrides or {} do
		p[k] = v
	end
	return mapedge.plan(p, area(0, 0, 256, 256), smallHeight)
end

-- Tests ------------------------------------------------------------------------------------------------------
test("module contract", function()
	check(mapedge.id == "mapedge" and mapedge.inputs == "area" and #mapedge.params > 0)
	check(
		type(mapedge.plan) == "function"
			and type(mapedge.apply) == "function"
			and type(mapedge.remove) == "function"
	)
end)

test("params: defaults, clamping, invalid choice, area forms", function()
	local p = mapedge.plan(
		{ breite = 99999, berghoehe = -5, wasserhoehe = 40, seed = 1 },
		area(0, 0, 100, 100),
		flat
	)
	check(p.params.breite == 2048 and p.params.berghoehe == 64 and p.params.wasserhoehe == 0)
	check(p.params.norden == "Gebirge" and p.params.barriere == true and p.params.horizontfelsen == true)
	check(not pcall(mapedge.plan, { norden = "Wald" }, area(0, 0, 100, 100), flat))
	local pts = { area = { { x = 3, y = 0, z = 5 }, { x = 99, y = 10, z = 101 } } }
	local q = mapedge.plan({}, pts, flat)
	check(
		q.rect.minX == 0 and q.rect.maxX == 100 and q.rect.minZ == 4 and q.rect.maxZ == 104,
		"snap outward to 4"
	)
end)

test("determinism and seed variation", function()
	check(deepEqual(smallPlan(), smallPlan()))
	local a, b, c = smallPlan({ seed = 7 }), smallPlan({ seed = 7 }), smallPlan({ seed = 8 })
	local differs = false
	for i = 0, 40 do
		local x, z = 260 + i * 3, 30 + i * 5
		check(a and mapedge.column(a, x, z).surface == mapedge.column(b, x, z).surface)
		differs = differs or mapedge.column(a, x, z).surface ~= mapedge.column(c, x, z).surface
	end
	check(differs, "seed must change the surface")
end)

test("edge continuity at d~0 and fixed sea level", function()
	local p = smallPlan()
	for _, pt in { { 258, 128 }, { 128, 258 } } do
		local col = mapedge.column(p, pt[1], pt[2])
		check(math.abs(col.surface - GROUND) < 3, `surface {col.surface} at {pt[1]},{pt[2]}`)
	end
	check(
		mapedge.column(p, -2, 128) == nil and mapedge.column(p, 128, -2) == nil,
		"Kein sides have no geometry"
	)
	check(mapedge.column(p, 128, 128) == nil, "nothing inside the rect")
	local fest = smallPlan({ meeresspiegel_fest = true, meeresspiegel = -18, wasserhoehe = -30 })
	check(fest.level == -18)
	check(smallPlan().level == GROUND - 2, "relative level = min sea-edge sample + wasserhoehe")
end)

test("corner blend has no seam at dx=0 or dz=0", function()
	local function slope(x, z)
		return 50 + x * 0.05 + z * 0.02
	end
	local p =
		mapedge.plan({ norden = "Gebirge", westen = "Gebirge", breite = 256 }, area(0, 0, 512, 512), slope)
	-- Corner cell vs strip cell across dx = 0 (N strip) and across dz = 0 (W strip).
	local a, b = mapedge.column(p, -2, -100), mapedge.column(p, 2, -100)
	check(math.abs(a.surface - b.surface) < 3, `dx seam {a.surface} vs {b.surface}`)
	local c, d = mapedge.column(p, -100, -2), mapedge.column(p, -100, 2)
	check(math.abs(c.surface - d.surface) < 3, `dz seam {c.surface} vs {d.surface}`)
end)

test("tiles: size, disjoint, outside the rect", function()
	local p = smallPlan()
	for i, t in p.tiles do
		check(t.cells <= 4194304 and t.x1 - t.x0 <= 256 and t.z1 - t.z0 <= 256)
		check(t.x1 <= p.rect.minX or t.x0 >= p.rect.maxX or t.z1 <= p.rect.minZ or t.z0 >= p.rect.maxZ)
		for j = i + 1, #p.tiles do
			local o = p.tiles[j]
			check(t.x1 <= o.x0 or o.x1 <= t.x0 or t.z1 <= o.z0 or o.z1 <= t.z0, "tiles overlap")
		end
	end
	local gebirge = mapedge.plan({ breite = 256 }, area(0, 0, 512, 512), flat)
	local sum = 0
	for _, t in gebirge.tiles do
		sum += (t.x1 - t.x0) * (t.z1 - t.z0)
	end
	check(sum == 4 * 512 * 256 + 4 * 256 * 256, "ring area " .. sum)
end)

test("walls: closed rectangle, segments <= 2048", function()
	local p = mapedge.plan({}, area(-8000, -8000, 8000, 8000), flat)
	local b = p.wallBounds
	local runs = { N = {}, S = {}, W = {}, E = {} }
	for _, w in p.walls do
		local len = (w.side == "N" or w.side == "S") and w.sx or w.sz
		check(len <= 2048 and w.sy <= 2048)
		local mid = (w.side == "N" or w.side == "S") and w.cx or w.cz
		table.insert(runs[w.side], { mid - len / 2, mid + len / 2 })
	end
	for side, list in runs do
		table.sort(list, function(a, c)
			return a[1] < c[1]
		end)
		local lo = (side == "N" or side == "S") and b.minX or b.minZ
		local hi = (side == "N" or side == "S") and b.maxX or b.maxZ
		check(list[1][1] == lo and list[#list][2] == hi, side .. " spans the full side")
		for i = 2, #list do
			check(list[i][1] == list[i - 1][2], side .. " has a gap")
		end
	end
	check(b.minX == -8000 - 0.3 * 512 and b.maxZ == 8000 + 0.3 * 512, "Gebirge wall offset 0.3*breite")
	check(#mapedge.plan({ barriere = false }, area(0, 0, 100, 100), flat).walls == 0)
end)

test("apply: mountains, sea, Kein side, rect untouched, carving, merge", function()
	local s = newServices()
	local t = s.Terrain
	setCell(t, 10, 5, 10, 20, 1, 0) -- inside the rect
	setCell(t, 64 + 3, 60, 10, 20, 1, 0) -- tower inside the E mountain strip, taller than the new surface
	setCell(t, 20, 60, 85, 20, 1, 0) -- hill cell inside the sea strip (z cell 85 = 340 studs)
	local before = snapshot(t)
	local p = smallPlan()
	local rec = mapedge.apply(p, s)
	check(rec.tiles == #p.tiles and s.Workspace:FindFirstChild("EldoriaTools"):FindFirstChild("mapedge"))
	local rect = p.rect
	-- Nothing inside the rect and nothing in the Kein strips (W, N) changed.
	forEachCell(t, function(x, y, z, m, sol, l)
		local sx, sz = x * 4, z * 4
		local inside = sx >= rect.minX and sx < rect.maxX and sz >= rect.minZ and sz < rect.maxZ
		local kein = (sx < rect.minX and sz < rect.maxZ) or (sz < rect.minZ and sx < rect.maxX)
		if inside or kein then
			check(before[key(x, y, z)] == `{m},{sol},{l}`, `modified cell {x},{y},{z} in untouched area`)
		end
	end)
	check(select(1, getCell(t, 10, 5, 10)) == 20, "pre-existing cell inside the rect stays")
	-- Mountain ridge on the east: highest solid cell near the crest.
	local top = -math.huge
	for z = 5, 60 do
		for y = 0, 60 do
			local _, sol = getCell(t, 64 + 35, y, z) -- 0.55*256 = 141 studs beyond maxX
			if sol > 0.5 then
				top = math.max(top, y * 4 + 4)
			end
		end
	end
	check(top - GROUND >= 0.65 * 96, `ridge {top - GROUND} too low`)
	check(
		select(2, getCell(t, 67, 60, 10)) == 1 and select(1, getCell(t, 67, 60, 10)) == 20,
		"merge never erases"
	)
	-- Sea on the south: water at the level over the sea floor, solid floor below, hill carved away.
	local levelCell = (p.level - 4) // 4
	local _, _, water = getCell(t, 32, levelCell, 100)
	local _, floorSolid = getCell(t, 32, levelCell - 12, 100)
	check(water > 0 and floorSolid == 1, "water over a solid sea floor")
	check(select(2, getCell(t, 20, 60, 85)) == 0, "sea columns carve existing terrain")
	-- Walls exist and are collidable, invisible.
	local wall = s.Workspace:FindFirstChild("EldoriaTools"):FindFirstChild("mapedge"):GetChildren()[1]
	check(wall.CanCollide and wall.Transparency == 1 and wall.Anchored and wall.CanTouch == false)
end)

test("remove restores the terrain exactly; safe twice; works without record", function()
	local s = newServices()
	setCell(s.Terrain, 20, 60, 85, 20, 1, 0)
	setCell(s.Terrain, 10, 5, 10, 8, 1, 0)
	local before = snapshot(s.Terrain)
	local rec = mapedge.apply(smallPlan(), s)
	check(not sameSnapshot(before, snapshot(s.Terrain)), "apply changed the terrain")
	check(s.ServerStorage:FindFirstChild("EldoriaToolsBackups"), "backups live in ServerStorage")
	mapedge.remove(nil, s)
	check(sameSnapshot(before, snapshot(s.Terrain)), "terrain differs after remove")
	check(s.ServerStorage:FindFirstChild("EldoriaToolsBackups") == nil)
	check(s.Workspace:FindFirstChild("EldoriaTools"):FindFirstChild("mapedge") == nil)
	mapedge.remove(rec, s)
	check(sameSnapshot(before, snapshot(s.Terrain)))
end)

test("failure mid-apply restores everything", function()
	local s = newServices()
	setCell(s.Terrain, 20, 60, 85, 20, 1, 0)
	local before = snapshot(s.Terrain)
	s.Terrain.failOnWrite = 4
	local ok, err = pcall(mapedge.apply, smallPlan(), s)
	check(not ok and tostring(err):find("simulated write failure"), tostring(err))
	check(sameSnapshot(before, snapshot(s.Terrain)), "terrain not restored")
	check(s.ServerStorage:FindFirstChild("EldoriaToolsBackups") == nil)
	check(s.Workspace:FindFirstChild("EldoriaTools"):FindFirstChild("mapedge") == nil)
	s.Terrain.failOnWrite = nil
	mapedge.apply(smallPlan(), s) -- possible again after the rollback
end)

test("re-apply is refused and keeps the first backup", function()
	local s = newServices()
	local before = snapshot(s.Terrain)
	mapedge.apply(smallPlan(), s)
	local after = snapshot(s.Terrain)
	local ok, err = pcall(mapedge.apply, smallPlan(), s)
	check(not ok and tostring(err):find("erst entfernen"), tostring(err))
	check(sameSnapshot(after, snapshot(s.Terrain)))
	mapedge.remove(nil, s)
	check(sameSnapshot(before, snapshot(s.Terrain)))
end)

test("a wrong backup size aborts and rolls back", function()
	local s = newServices()
	local copy = s.Terrain.CopyRegion
	s.Terrain.CopyRegion = function(self, r)
		local region = copy(self, r)
		region.SizeInCells = vec(1, 1, 1)
		return region
	end
	local ok, err = pcall(mapedge.apply, smallPlan(), s)
	check(not ok and tostring(err):find("Backup"), tostring(err))
	check(s.Workspace:FindFirstChild("EldoriaTools"):FindFirstChild("mapedge") == nil)
end)

test("16000x16000 with varying ground stays within limits", function()
	local function hilly(x, z)
		return 241 + 259 * math.sin(x / 3000) * math.cos(z / 3000)
	end
	for name, sides in { Gebirge = {}, gemischt = { norden = "Meer", westen = "Kein" } } do
		local params = { norden = "Gebirge", sueden = "Gebirge", osten = "Gebirge", westen = "Gebirge" }
		for k, v in sides do
			params[k] = v
		end
		local p = mapedge.plan(params, area(-8000, -8000, 8000, 8000), hilly)
		check(p.stats.tiles > 300 and p.stats.voxels <= 300e6, `{name}: {p.stats.voxels} voxels`)
		check(p.stats.estimatedBackupMB <= 900)
		print(`  {name}: tiles={p.stats.tiles} voxels={p.stats.voxels} backupMB={p.stats.estimatedBackupMB}`)
	end
end)

test("sea tiles reach water level and rim in yMax", function()
	local p = mapedge.plan(
		{ sueden = "Meer", meeresspiegel_fest = true, meeresspiegel = 400, berghoehe = 200 },
		area(0, 0, 512, 512),
		flat
	)
	for _, t in p.tiles do
		if t.sides[1] == "S" then
			check(t.yMax >= 400 + 0.5 * 200 and t.yMin <= 400 - p.params.meerestiefe)
		end
	end
end)

test("Kein side: no cliff in the corner square, seams at x = maxX and z = minZ", function()
	for _, kind in { "Gebirge", "Meer" } do
		local p = mapedge.plan(
			{ norden = "Kein", osten = kind, sueden = "Kein", westen = "Kein", breite = 512, berghoehe = 220 },
			area(0, 0, 1024, 1024),
			flat
		)
		local r = p.rect
		local prev = nil
		for z = r.minZ - 510, r.minZ - 2, 8 do
			local col = mapedge.column(p, r.maxX + 2, z)
			check(col, `{kind}: column missing at z={z}`)
			check(math.abs(col.surface - GROUND) <= 3, `{kind}: surface {col.surface} at x=maxX+2, z={z}`)
			check(not prev or math.abs(col.surface - prev) <= 8, `{kind}: jump along x=maxX at z={z}`)
			prev = col.surface
			check(mapedge.column(p, r.maxX - 2, z) == nil, "no geometry beside the Kein side")
		end
		-- Seam at z = minZ: strip column vs corner column.
		for _, dx in { 2, 50, 150, 300, 500 } do
			local a = mapedge.column(p, r.maxX + dx, r.minZ + 2)
			local b = mapedge.column(p, r.maxX + dx, r.minZ - 2)
			check(
				math.abs(a.surface - b.surface) <= 8,
				`{kind}: z seam {a.surface} vs {b.surface} at dx={dx}`
			)
		end
		if kind == "Meer" then
			-- A lone-Meer corner keeps sea = 1 over the whole active area.
			check(mapedge.column(p, r.maxX + 100, r.minZ - 300).sea == 1, "lone Meer corner keeps sea = 1")
		else
			-- Faded flat ground gets neither rock nor snow.
			check(mapedge.column(p, r.maxX + 2, r.minZ - 500).mat == 2, "faded flat ground is grass")
		end
	end
end)

test("mountain crest heights vary along one side by >= 0.15 * berghoehe", function()
	local p = mapedge.plan({
		norden = "Kein",
		osten = "Gebirge",
		sueden = "Kein",
		westen = "Kein",
		breite = 512,
		berghoehe = 220,
	}, area(0, 0, 2048, 2048), flat)
	local lo, hi = math.huge, -math.huge
	for z = 8, 2040, 16 do
		local crest = -math.huge
		for d = 4, 508, 8 do
			crest = math.max(crest, mapedge.column(p, p.rect.maxX + d, z).surface - GROUND)
		end
		lo, hi = math.min(lo, crest), math.max(hi, crest)
		check(crest >= 0.65 * 220, `crest {crest} too low at z={z}`)
	end
	check(hi - lo >= 0.15 * 220, `crest heights vary only {hi - lo}`)
end)

test("sea rim always clears a viewer on the shore, even on high edge ground", function()
	for _, height in { 64, 220 } do
		local level = GROUND - 30 -- edge ground stands 30 studs above the water
		local p = mapedge.plan({
			norden = "Kein",
			osten = "Kein",
			sueden = "Meer",
			westen = "Kein",
			breite = 512,
			berghoehe = height,
			meeresspiegel_fest = true,
			meeresspiegel = level,
		}, area(0, 0, 512, 512), flat)
		local floorTop = level + math.max(0.15 * height, GROUND - level + 24)
		local capTop = level + math.max(0.5 * height, GROUND - level + 24)
		local lo, hi = math.huge, -math.huge
		for x = 2, 510, 4 do
			local s = mapedge.column(p, x, p.rect.maxZ + 510).surface
			check(
				s >= floorTop - 1e-6 and s <= capTop + 1e-6,
				`H={height}: rim top {s} outside {floorTop}..{capTop}`
			)
			lo, hi = math.min(lo, s), math.max(hi, s)
		end
		check(hi - lo > 0 or capTop == floorTop, "rim top is not perfectly flat")
		for _, t in p.tiles do
			check(t.yMax >= capTop, `H={height}: tile yMax {t.yMax} below capTop {capTop}`)
		end
		check(p.wallBounds and p.walls[1].cy + p.walls[1].sy / 2 >= capTop, "wall covers the rim")
	end
end)

print(`{total - failures}/{total} passed`)
if failures > 0 then
	process.exit(1)
end
