--[[
	Eldoria - swimmable Terrain water and FX waterfalls under the toy dwarf castle viaduct (Studio tool, NOT shipped, not
	mapped in any project file). Works alone, in Edit mode only. Usage: docs/TOY-DWARF-ROBLOX.md, section "Water".
	No side effect on require. Load it as a ModuleScript or by source (loadstring in the command bar).

	  local W = require(game.ServerStorage._VR_Tools.ToyDwarfWater)
	  W.build()    digs two basins into the ground, fills them with Terrain water, places two FX waterfall markers
	  W.remove()   clears exactly the Terrain it filled, deletes the folder, puts the original ground part back
	  W.defaults() the default options as a table

	DEFAULTS (world studs, castle as built at the origin of the test place, ground top y = 0)
	  north basin x 16..92, z -88..-36   south basin x 16..92, z -12..136   (4 stud grid; the strip z -36..-12 stays dry stone)
	  bed y -8, water surface y -1, rock under the bed down to y -16, rock rims 4 studs wide on the open sides
	  one sloped exit ramp per basin (east end), rock ledges up to y 0 under every low part of workspace.ToyDwarfLandscape
	  that reaches into a basin (bottom < 1 stud: rocks, crystals, pillar bases, ground tiles; viaduct parts are skipped)
	  two WaterfallAnchor_* markers on the north cliff front (z -88) falling into the north basin

	GROUND  Only ONE axis-aligned, anchored Part covering both basins (the test place Baseplate, 2048 x 16 x 2048 at 0, -8, 0).
	        It is cut into pieces around the basins and the original is kept in ServerStorage.ToyDwarfWaterOriginal.
	        Anything else is refused with a message; so is Terrain that is not empty in the basin region. An earlier build
	        (folder or stored original present) is refused too: run W.remove() first. Vier Reiche has Terrain ground, NOT covered.
	RESULT  { ok = true, ... } or { ok = false, error = text }. A refused call changes nothing.
	OPTIONS see M.defaults(): groundY, surfaceY, bedY, rockDepth, basins, waterfalls, faceZ, fallOffset, cliffTop, lowBelow, ledgeSkip.
]]

local M = {}

local ServerStorage = game:GetService("ServerStorage")

local FOLDER, LANDSCAPE, STORE = "ToyDwarfWater", "ToyDwarfLandscape", "ToyDwarfWaterOriginal"
local FX_TAG = "EldoriaFx"
local CELL = 4 -- Terrain voxel size in studs
local EPS = 1e-3

-- ---------------------------------------------------------------------------------------------- settings

function M.defaults()
	return {
		groundY = 0,
		surfaceY = -1, -- water surface, slightly below the ground
		bedY = -8, -- top of the rock bed
		rockDepth = 8, -- rock below the bed (the test place Baseplate is 16 thick: bed -8, floor -16)
		basins = {
			{
				name = "north",
				x0 = 16,
				x1 = 92,
				z0 = -88,
				z1 = -36,
				rim = { w = 4, e = 4, n = 0, s = 0 }, -- rock rim outside the water; 0 where a part or the strip stands
				ramp = { side = "east", at = -60, width = 16, run = 24 }, -- at = centre along the edge
			},
			{
				name = "south",
				x0 = 16,
				x1 = 92,
				z0 = -12,
				z1 = 136,
				rim = { w = 4, e = 4, n = 0, s = 4 },
				ramp = { side = "east", at = 48, width = 16, run = 24 },
			},
		},
		-- FX markers on the north cliff front; z = faceZ + fallOffset, the top is read from the cliff pieces or cliffTop
		faceZ = -88,
		fallOffset = 0.4,
		cliffTop = 32.5,
		waterfalls = { { x = 34, width = 8, basin = "north" }, { x = 44, width = 6, basin = "north" } },
		lowBelow = 1, -- a part whose bottom is below this stands on the ground and gets a ledge
		ledgeSkip = { "viaduct" }, -- name parts (lower case) that may dip into the water
	}
end

local SIDES = { east = true, west = true, north = true, south = true }

local function fail(text)
	error(text, 0)
end

local function aligned(value)
	return type(value) == "number" and value == value and math.abs(value) < 1e6 and value % CELL == 0
end

local function finite(value)
	return type(value) == "number" and value == value and math.abs(value) < 1e6
end

local function settings(options)
	local cfg = M.defaults()
	for key, value in options or {} do
		if cfg[key] == nil then
			fail("unknown option " .. tostring(key))
		end
		cfg[key] = value
	end
	for _, key in { "groundY", "bedY", "rockDepth" } do
		if not aligned(cfg[key]) then
			fail(key .. " must be a multiple of " .. CELL .. " studs")
		end
	end
	if not finite(cfg.surfaceY) or cfg.surfaceY <= cfg.bedY or cfg.surfaceY >= cfg.groundY then
		fail("surfaceY must lie between bedY and groundY")
	end
	if cfg.rockDepth <= 0 or cfg.bedY >= cfg.groundY then
		fail("rockDepth must be positive and bedY below groundY")
	end
	if
		not (finite(cfg.faceZ) and finite(cfg.fallOffset) and finite(cfg.cliffTop) and finite(cfg.lowBelow))
	then
		fail("faceZ, fallOffset, cliffTop and lowBelow must be finite numbers")
	end
	cfg.floorY = cfg.bedY - cfg.rockDepth
	local seen = {}
	if type(cfg.basins) ~= "table" or #cfg.basins == 0 then
		fail("basins must be a list")
	end
	for index, basin in cfg.basins do
		local label = "basin " .. tostring(basin.name or index)
		if type(basin.name) ~= "string" or basin.name == "" or seen[basin.name] then
			fail(label .. ": name missing or used twice")
		end
		seen[basin.name] = basin
		for _, key in { "x0", "x1", "z0", "z1" } do
			if not aligned(basin[key]) then
				fail(label .. ": " .. key .. " must be a multiple of " .. CELL)
			end
		end
		if basin.x0 >= basin.x1 or basin.z0 >= basin.z1 then
			fail(label .. ": empty")
		end
		local rim = basin.rim or {}
		basin.rim = { w = rim.w or 0, e = rim.e or 0, n = rim.n or 0, s = rim.s or 0 }
		for side, width in basin.rim do
			if not aligned(width) or width < 0 then
				fail(label .. ": rim " .. side .. " must be a multiple of " .. CELL)
			end
		end
		basin.hole = {
			x0 = basin.x0 - basin.rim.w,
			x1 = basin.x1 + basin.rim.e,
			z0 = basin.z0 - basin.rim.n,
			z1 = basin.z1 + basin.rim.s,
		}
		local ramp = basin.ramp
		if ramp ~= nil then
			if
				not SIDES[ramp.side]
				or not aligned(ramp.width)
				or not aligned(ramp.run)
				or not finite(ramp.at)
			then
				fail(label .. ": ramp needs side, at, width and run (multiples of " .. CELL .. ")")
			end
			local horizontal = ramp.side == "east" or ramp.side == "west"
			local lo, hi =
				if horizontal then basin.z0 else basin.x0, if horizontal then basin.z1 else basin.x1
			local run = if horizontal then basin.x1 - basin.x0 else basin.z1 - basin.z0
			if
				ramp.width <= 0
				or ramp.run <= 0
				or ramp.run > run
				or (ramp.at - ramp.width / 2) % CELL ~= 0
				or ramp.at - ramp.width / 2 < lo
				or ramp.at + ramp.width / 2 > hi
			then
				fail(label .. ": the ramp does not fit into the basin edge")
			end
		end
	end
	for first = 1, #cfg.basins do
		for second = first + 1, #cfg.basins do
			local a, b = cfg.basins[first].hole, cfg.basins[second].hole
			if a.x0 < b.x1 and b.x0 < a.x1 and a.z0 < b.z1 and b.z0 < a.z1 then
				fail("the basins (with their rims) overlap")
			end
		end
	end
	if type(cfg.waterfalls) ~= "table" then
		fail("waterfalls must be a list")
	end
	for index, fall in cfg.waterfalls do
		local basin = seen[fall.basin or ""]
		if basin == nil or not finite(fall.x) or not finite(fall.width) or fall.width <= 0 then
			fail("waterfall " .. index .. " needs x, width and the name of a basin")
		end
		if fall.x - fall.width / 2 < basin.x0 or fall.x + fall.width / 2 > basin.x1 then
			fail("waterfall " .. index .. " is outside the x range of its basin")
		end
		local z = fall.z or cfg.faceZ + cfg.fallOffset
		if z < basin.z0 - 1 or z > basin.z1 + 1 then
			fail("waterfall " .. index .. " does not stand at its basin (z " .. z .. ")")
		end
	end
	return cfg
end

-- ---------------------------------------------------------------------------------------------- geometry

local function boundsOf(parts)
	local lo, hi
	for _, part in parts do
		local cf, size = part.CFrame, part.Size
		local right, up, look = cf.RightVector, cf.UpVector, cf.LookVector
		local half = Vector3.new(
			(math.abs(right.X) * size.X + math.abs(up.X) * size.Y + math.abs(look.X) * size.Z) / 2,
			(math.abs(right.Y) * size.X + math.abs(up.Y) * size.Y + math.abs(look.Y) * size.Z) / 2,
			(math.abs(right.Z) * size.X + math.abs(up.Z) * size.Y + math.abs(look.Z) * size.Z) / 2
		)
		local at = cf.Position
		local a, b = at - half, at + half
		lo = if lo then Vector3.new(math.min(lo.X, a.X), math.min(lo.Y, a.Y), math.min(lo.Z, a.Z)) else a
		hi = if hi then Vector3.new(math.max(hi.X, b.X), math.max(hi.Y, b.Y), math.max(hi.Z, b.Z)) else b
	end
	return lo, hi
end

local function partsOf(inst)
	local list = {}
	if inst:IsA("BasePart") then
		table.insert(list, inst)
	end
	for _, child in inst:GetDescendants() do
		if child:IsA("BasePart") then
			table.insert(list, child)
		end
	end
	return list
end

local function snapDown(value)
	return math.floor((value + EPS) / CELL) * CELL
end

local function snapUp(value)
	return math.ceil((value - EPS) / CELL) * CELL
end

local function upright(cf)
	return cf.RightVector.X > 0.999 and cf.UpVector.Y > 0.999
end

-- Visits every instance below root except the named subtrees.
local function walk(root, skip, visit)
	for _, child in root:GetChildren() do
		if not skip[child.Name] or child.Parent ~= workspace then
			visit(child)
			walk(child, skip, visit)
		end
	end
end

-- The ground part: one axis-aligned anchored Part covering every hole at the ground height, nothing else in the way.
local function findGround(cfg)
	local candidates, others = {}, {}
	local skip = { [LANDSCAPE] = true, [FOLDER] = true, Terrain = true, Camera = true }
	walk(workspace, skip, function(inst)
		if not inst:IsA("BasePart") or inst.ClassName == "Terrain" then
			return
		end
		local lo, hi = boundsOf({ inst })
		local covers = true
		for _, basin in cfg.basins do
			local h = basin.hole
			covers = covers and lo.X <= h.x0 and hi.X >= h.x1 and lo.Z <= h.z0 and hi.Z >= h.z1
		end
		if
			covers
			and inst.ClassName == "Part"
			and inst.Shape == Enum.PartType.Block
			and inst.Anchored
			and upright(inst.CFrame)
			and math.abs(hi.Y - cfg.groundY) <= 0.5
		then
			table.insert(candidates, inst)
			return
		end
		for _, basin in cfg.basins do
			local h = basin.hole
			if
				hi.X > h.x0 + EPS
				and lo.X < h.x1 - EPS
				and hi.Z > h.z0 + EPS
				and lo.Z < h.z1 - EPS
				and hi.Y > cfg.floorY + EPS
				and lo.Y < cfg.groundY - 0.5
			then
				table.insert(others, inst:GetFullName())
				return
			end
		end
	end)
	if #candidates == 0 then
		fail(
			"no single anchored, axis-aligned Part covers both basins with its top at y = "
				.. cfg.groundY
				.. " (the test place Baseplate, 2048 x 16 x 2048 at 0, -8, 0, is supported). "
				.. "Terrain ground such as Vier Reiche is not supported."
		)
	end
	if #candidates > 1 then
		local names = {}
		for _, part in candidates do
			table.insert(names, part:GetFullName())
		end
		fail("more than one ground part covers the basins: " .. table.concat(names, ", "))
	end
	if #others > 0 then
		fail(
			"other parts reach into the basin region and are not part of the landscape: "
				.. table.concat(others, ", ", 1, math.min(#others, 5))
		)
	end
	return candidates[1]
end

local function checkTerrainEmpty(cfg)
	local terrain = workspace.Terrain
	for _, basin in cfg.basins do
		local h = basin.hole
		local low = Vector3.new(h.x0, cfg.floorY, h.z0)
		local materials = terrain:ReadVoxels(Region3.new(low, Vector3.new(h.x1, cfg.groundY, h.z1)), CELL)
		-- ReadVoxels arrays also carry a Size field, so count up to it instead of iterating
		local size = materials.Size
		for ix = 1, size.X do
			local plane = materials[ix]
			for iy = 1, size.Y do
				local row = plane[iy]
				for iz = 1, size.Z do
					local material = row[iz]
					if material ~= Enum.Material.Air then
						fail(
							string.format(
								"the terrain of basin %s is not empty (%s at x %d, y %d, z %d); "
									.. "dig elsewhere or clear it first",
								basin.name,
								tostring(material),
								h.x0 + (ix - 1) * CELL,
								cfg.floorY + (iy - 1) * CELL,
								h.z0 + (iz - 1) * CELL
							)
						)
					end
				end
			end
		end
	end
end

-- Rock ledges under the low parts of the landscape that reach into a basin; the tops of the cliff fronts for the falls.
local function scanLandscape(cfg)
	local ledges, cliffs, seen = {}, {}, {}
	local root = workspace:FindFirstChild(LANDSCAPE)
	if root == nil then
		return ledges, cliffs, false
	end
	local function unit(inst)
		local name = string.lower(inst.Name)
		local parts = partsOf(inst)
		if #parts == 0 then
			return
		end
		if string.find(name, "cliff", 1, true) and not string.find(name, "cap", 1, true) then
			local lo, hi = boundsOf(parts)
			table.insert(cliffs, { lo = lo, hi = hi })
		end
		for _, skip in cfg.ledgeSkip do
			if string.find(name, skip, 1, true) then
				return
			end
		end
		local low = {}
		for _, part in parts do
			local bottom = boundsOf({ part })
			if bottom.Y < cfg.lowBelow then
				table.insert(low, part)
			end
		end
		if #low == 0 then
			return
		end
		local lo, hi = boundsOf(low)
		for _, basin in cfg.basins do
			local x0, x1 = math.max(snapDown(lo.X), basin.x0), math.min(snapUp(hi.X), basin.x1)
			local z0, z1 = math.max(snapDown(lo.Z), basin.z0), math.min(snapUp(hi.Z), basin.z1)
			-- a real overlap with the water, not only a touch
			if
				hi.X > basin.x0 + 0.05
				and lo.X < basin.x1 - 0.05
				and hi.Z > basin.z0 + 0.05
				and lo.Z < basin.z1 - 0.05
			then
				local key = string.format("%s %d %d %d %d", basin.name, x0, z0, x1, z1)
				if not seen[key] then
					seen[key] = true
					table.insert(
						ledges,
						{ basin = basin.name, name = inst.Name, x0 = x0, x1 = x1, z0 = z0, z1 = z1 }
					)
				end
			end
		end
	end
	local function descend(parent)
		for _, child in parent:GetChildren() do
			if child:IsA("Folder") then
				descend(child)
			else
				unit(child)
			end
		end
	end
	descend(root)
	return ledges, cliffs, true
end

local function planFalls(cfg, ledges, cliffs)
	local falls, warnings = {}, {}
	for index, fall in cfg.waterfalls do
		local z = fall.z or cfg.faceZ + cfg.fallOffset
		local x0, x1 = fall.x - fall.width / 2, fall.x + fall.width / 2
		local top = fall.top
		if top == nil then
			top = cfg.cliffTop
			local best
			for _, cliff in cliffs do
				if
					math.abs(cliff.hi.Z - cfg.faceZ) <= 0.5
					and cliff.hi.X > x0
					and cliff.lo.X < x1
					and cliff.lo.Y < cfg.surfaceY + 20
				then
					best = math.max(best or -math.huge, cliff.hi.Y)
				end
			end
			top = best or top
		end
		if top - cfg.surfaceY < 4 then
			fail("waterfall " .. index .. " would be lower than 4 studs")
		end
		for _, ledge in ledges do
			if
				ledge.basin == fall.basin
				and x0 < ledge.x1
				and x1 > ledge.x0
				and z >= ledge.z0
				and z <= ledge.z1
			then
				table.insert(warnings, "waterfall " .. index .. " lands on the ledge of " .. ledge.name)
			end
		end
		table.insert(
			falls,
			{ x = fall.x, z = z, width = fall.width, top = top, basin = fall.basin, index = index }
		)
	end
	return falls, warnings
end

-- Pieces of the ground box around the holes: slabs between the z edges, minus the holes that cover the whole slab.
local function groundPieces(box, holes)
	local zs = { box.z0, box.z1 }
	for _, h in holes do
		table.insert(zs, h.z0)
		table.insert(zs, h.z1)
	end
	table.sort(zs)
	local pieces = {}
	for index = 1, #zs - 1 do
		local za, zb = zs[index], zs[index + 1]
		if zb - za > EPS then
			local cuts = {}
			for _, h in holes do
				if h.z0 <= za + EPS and h.z1 >= zb - EPS then
					table.insert(cuts, h)
				end
			end
			table.sort(cuts, function(a, b)
				return a.x0 < b.x0
			end)
			local from = box.x0
			for _, h in cuts do
				if h.x0 - from > EPS then
					table.insert(pieces, { x0 = from, x1 = h.x0, z0 = za, z1 = zb })
				end
				from = math.max(from, h.x1)
			end
			if box.x1 - from > EPS then
				table.insert(pieces, { x0 = from, x1 = box.x1, z0 = za, z1 = zb })
			end
		end
	end
	return pieces
end

-- ---------------------------------------------------------------------------------------------- terrain

local function block(x0, y0, z0, x1, y1, z1, material)
	workspace.Terrain:FillBlock(
		CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2),
		Vector3.new(x1 - x0, y1 - y0, z1 - z0),
		material
	)
end

local function fillsText(cfg)
	local list = {}
	for _, basin in cfg.basins do
		local h = basin.hole
		table.insert(
			list,
			string.format("%d,%d,%d,%d,%d,%d", h.x0, cfg.floorY, h.z0, h.x1, cfg.groundY, h.z1)
		)
	end
	return table.concat(list, ";")
end

local function clearFills(text)
	for region in string.gmatch(text, "[^;]+") do
		local n = {}
		for number in string.gmatch(region, "[^,]+") do
			table.insert(n, tonumber(number))
		end
		if #n == 6 then
			block(n[1], n[2], n[3], n[4], n[5], n[6], Enum.Material.Air)
		end
	end
end

-- Right angle for FillWedge: the tall end (local +Z) stands at the edge of the basin.
local RAMP_TURN = { south = 0, east = math.pi / 2, north = math.pi, west = -math.pi / 2 }

local function digBasin(cfg, basin, ledges)
	local Rock = Enum.Material.Rock
	local h = basin.hole
	block(h.x0, cfg.floorY, h.z0, h.x1, cfg.bedY, h.z1, Rock) -- bed
	local rim = basin.rim
	if rim.w > 0 then
		block(h.x0, cfg.bedY, h.z0, basin.x0, cfg.groundY, h.z1, Rock)
	end
	if rim.e > 0 then
		block(basin.x1, cfg.bedY, h.z0, h.x1, cfg.groundY, h.z1, Rock)
	end
	if rim.n > 0 then
		block(basin.x0, cfg.bedY, h.z0, basin.x1, cfg.groundY, basin.z0, Rock)
	end
	if rim.s > 0 then
		block(basin.x0, cfg.bedY, basin.z1, basin.x1, cfg.groundY, h.z1, Rock)
	end
	block(basin.x0, cfg.bedY, basin.z0, basin.x1, cfg.surfaceY, basin.z1, Enum.Material.Water)
	for _, ledge in ledges do
		if ledge.basin == basin.name then
			block(ledge.x0, cfg.bedY, ledge.z0, ledge.x1, cfg.groundY, ledge.z1, Rock)
		end
	end
	local ramp = basin.ramp
	if ramp then
		local height = cfg.groundY - cfg.bedY
		local cx, cz
		if ramp.side == "east" then
			cx, cz = basin.x1 - ramp.run / 2, ramp.at
		elseif ramp.side == "west" then
			cx, cz = basin.x0 + ramp.run / 2, ramp.at
		elseif ramp.side == "north" then
			cx, cz = ramp.at, basin.z0 + ramp.run / 2
		else
			cx, cz = ramp.at, basin.z1 - ramp.run / 2
		end
		workspace.Terrain:FillWedge(
			CFrame.new(cx, cfg.bedY + height / 2, cz) * CFrame.Angles(0, RAMP_TURN[ramp.side], 0),
			Vector3.new(ramp.width, height, ramp.run),
			Rock
		)
	end
end

-- ---------------------------------------------------------------------------------------------- build and remove

local function guarded(work, options)
	if game:GetService("RunService"):IsRunning() then
		return { ok = false, error = "run this in Edit mode, not during a playtest" }
	end
	local ok, result = pcall(work, options or {})
	if not ok then
		return { ok = false, error = tostring(result) }
	end
	result.ok = true
	return result
end

-- Clears the filled regions, deletes the folder and puts the original ground part back.
local function teardown()
	local folder, store = workspace:FindFirstChild(FOLDER), ServerStorage:FindFirstChild(STORE)
	local removed, restored = false, false
	if folder then
		local fills = folder:GetAttribute("Fills")
		if type(fills) == "string" then
			clearFills(fills)
		end
		folder:Destroy()
		removed = true
	end
	if store then
		local home = store:FindFirstChild("OriginalParent")
		local parent = if home and home.Value then home.Value else workspace
		for _, child in store:GetChildren() do
			if child:IsA("BasePart") then
				child.Parent = parent
				restored = true
			end
		end
		store:Destroy()
	end
	return removed, restored
end

local function newFolder(name, parent)
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

local function mutate(cfg, ground, ledges, falls)
	local store = newFolder(STORE, ServerStorage)
	local home = Instance.new("ObjectValue")
	home.Name = "OriginalParent"
	home.Value = ground.Parent
	home.Parent = store
	ground.Parent = store
	local folder = newFolder(FOLDER, workspace)
	folder:SetAttribute("Fills", fillsText(cfg)) -- before any fill, so that a rollback knows what to clear
	folder:SetAttribute("Basins", #cfg.basins)
	local lo, hi = boundsOf({ ground })
	local holes = {}
	for _, basin in cfg.basins do
		table.insert(holes, basin.hole)
	end
	local pieces = groundPieces({ x0 = lo.X, x1 = hi.X, z0 = lo.Z, z1 = hi.Z }, holes)
	local pieceFolder = newFolder("Ground", folder)
	for index, rect in pieces do
		local piece = ground:Clone()
		piece.Name = "GroundPiece" .. index
		piece.Size = Vector3.new(rect.x1 - rect.x0, hi.Y - lo.Y, rect.z1 - rect.z0)
		piece.CFrame = CFrame.new((rect.x0 + rect.x1) / 2, (lo.Y + hi.Y) / 2, (rect.z0 + rect.z1) / 2)
		piece.Parent = pieceFolder
	end
	for _, basin in cfg.basins do
		digBasin(cfg, basin, ledges)
	end
	for _, fall in falls do
		local marker = Instance.new("Part")
		marker.Name = "WaterfallAnchor_" .. fall.basin .. "_" .. fall.index
		marker.Size = Vector3.new(fall.width, fall.top - cfg.surfaceY, 0.4)
		-- the sheet faces the LookVector: +Z, away from the cliff, into the basin
		marker.CFrame = CFrame.new(fall.x, (fall.top + cfg.surfaceY) / 2, fall.z)
			* CFrame.Angles(0, math.pi, 0)
		marker.Anchored = true
		marker.CanCollide = false
		marker.CanTouch = false
		marker.CanQuery = false
		marker.CastShadow = false
		marker.Transparency = 1
		marker:AddTag(FX_TAG)
		marker.Parent = folder
	end
	return #pieces
end

function M.build(options)
	return guarded(function(opts)
		local cfg = settings(opts)
		local folder, store = workspace:FindFirstChild(FOLDER), ServerStorage:FindFirstChild(STORE)
		if folder and store == nil then
			fail(
				"an earlier build exists but ServerStorage."
					.. STORE
					.. " has lost the original ground; nothing changed"
			)
		end
		if folder or store then
			fail("an earlier build exists (or its stored ground); run W.remove() first, nothing changed")
		end
		local ground = findGround(cfg)
		checkTerrainEmpty(cfg)
		local ledges, cliffs, landscape = scanLandscape(cfg)
		local falls, warnings = planFalls(cfg, ledges, cliffs)
		if not landscape then
			table.insert(warnings, "workspace." .. LANDSCAPE .. " not found: no ledges, falls at cliffTop")
		end
		-- Nothing in the place was changed up to here.
		local ok, pieces = pcall(mutate, cfg, ground, ledges, falls)
		if not ok then
			teardown()
			fail(tostring(pieces))
		end
		local ramps = 0
		for _, basin in cfg.basins do
			ramps += if basin.ramp then 1 else 0
		end
		return {
			basins = #cfg.basins,
			groundPieces = pieces,
			ledges = #ledges,
			ledgeList = ledges,
			ramps = ramps,
			waterfalls = #falls,
			fallList = falls,
			warnings = warnings,
		}
	end, options)
end

function M.remove()
	return guarded(function()
		local folder, store = workspace:FindFirstChild(FOLDER), ServerStorage:FindFirstChild(STORE)
		if folder and store == nil then
			fail(
				"ServerStorage."
					.. STORE
					.. " is missing: the original ground cannot be restored, nothing changed"
			)
		end
		local removed, restored = teardown()
		return { removed = removed, restored = restored }
	end)
end

return M
