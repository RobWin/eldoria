--[[
	Eldoria - swaps the old houses of the human settlements of "Vier Reiche" for houses of the Crown house kit, each on the
	spot of the old one (Studio tool, NOT shipped, not mapped in any project file). Sibling of vr_woodswap.luau.
	Not run in Studio yet, see docs/CROWN-HOUSE-KIT.md.

	  local C = require(game.ServerStorage._VR_Tools.CrownSwap)
	  C.report("village_muehlfurt")     dry pass: what would be swapped and what stays, with the reason; writes nothing
	  C.apply("village_muehlfurt")      a second call does nothing (result.already)
	  C.restore("village_muehlfurt")    puts the old houses back, also after an interrupted apply
	  C.size()                          MB of the map, the records of all three tools included

	MOUNT   in ServerStorage._VR_Tools:  CrownSwap = this file, CrownHouseData = crown_house_data.luau,
	        Villages = vr_villages.luau (the current one; replace the mounted vr_woodswap.luau as well).
	RESULT  { ok = true, ... } or { ok = false, error = text }. Edit mode only, deterministic, no random numbers.

	WHICH   KITS below. A house of vr_woodswap counts as the house it replaced (attribute WoodSwap). Houses in <village>.Buildings
	        and in the output folder of vr_villages. All others stay.
	        A house mapped to barn that is too small for it becomes a barn_small, else a hut (SMALLER). Rows of report.buildings
	        and report.skipped: mapped = kind from KITS, kind = the chosen one (nil when none fits or none was tried).
	FIT     Front on the old front, door as near to the old door as the old footprint allows. The new house never leaves the
	        old footprint. Otherwise, or with a loot, camp or start marker in the house, the old one stays (report.skipped).
	        report.warnings: things that stand where the new door swings; they are not moved.
	MODULES Models in ServerStorage.VR_CrownLib named after the asset, if that folder exists (it is left alone). Otherwise the
	        uploads are loaded for the assembly and dropped again; the houses are clones and do not need them.
	RECORD  ServerStorage.VR_CrownSwap.<name>, complete before the first change, same form as VR_Villages. The old houses with
	        the props and effects in them wait there. While it exists vr_villages and vr_woodswap refuse to build and clear.
	        The terrain keeps its shape: only Grass below a new house becomes LeafyGrass.
]]

local M = {}

local ServerStorage = game:GetService("ServerStorage")

local PLACES = {
	village_aehrenfeld = true,
	village_koenigsbruecke = true,
	village_muehlfurt = true,
	castle_crownkeep = true,
}

local KITS = {
	["env-hum-village-cottage"] = "hut",
	["env-hum-log-house"] = "hut",
	["env-hum-stone-cottage"] = "hut",
	["env-hum-long-house"] = "barn",
	["env-hum-village-storehouse"] = "barn",
	["env-hum-village-farmhouse"] = "barn",
	["placeholder-hum-smithy"] = "smithy",
}

-- Tried in this order when the old footprint is too small; no other reason leads to a smaller house.
local SMALLER = {
	barn = { "barn_small", "hut" },
}

-- Asset ids: assets/catalog/roblox-model-ids-crown.md. meshes: centre and size of every mesh in the frame of the module (front
-- = +Z), read from assets/export/<asset>.glb. The meshes of an upload are recognised by them, not by their names.
local ASSETS = {
	["env-crownhouse-corner-post"] = {
		id = 135556602600212,
		meshes = { { 0, 0.85, 0, 1.882, 1.7, 1.882 }, { 0, 7.8, 0, 1.588, 12.4, 1.566 } },
	},
	["env-crownhouse-floor"] = {
		id = 128116800319606,
		meshes = { { 0.007, 0.313, 0, 8.015, 0.626, 8 } },
	},
	["env-crownhouse-gable-end"] = {
		id = 112484873632852,
		meshes = {
			{ 0, 3.865, 0, 17.178, 7.73, 0.84 },
			{ 0, 3.545, 0.8, 19.534, 8.87, 1.6 },
			{ -0.007, 3.708, 0.669, 20.321, 9.971, 2.761 },
		},
	},
	["env-crownhouse-roof-bay"] = {
		id = 100030088347436,
		meshes = { { 0, 3.545, 0, 8, 8.87, 19.534 }, { 0, 3.738, 0.005, 8, 9.846, 20.143 } },
	},
	["env-crownhouse-wall-door"] = {
		id = 93453882807976,
		leaf = 1, -- index of the door leaf in meshes
		meshes = {
			{ -0.01, 6.6, 0.357, 8.92, 11.84, 1.065 },
			{ 0, 8, 0, 16, 11.6, 0.84 },
			{ 0, 0.85, 0.037, 15.94, 1.75, 1.425 },
			{ -0.022, 7.016, 0, 16.066, 14.033, 1.61 },
		},
	},
	["env-crownhouse-wall-open"] = {
		id = 91594027688556,
		meshes = { { 0, 0.55, 0, 8, 1.1, 1.3 }, { 0, 7.466, 0, 8.088, 13.133, 1.292 } },
	},
	["env-crownhouse-wall-plaster"] = {
		id = 122257012023530,
		meshes = {
			{ 0, 7.6, 0, 8, 10.8, 0.84 },
			{ 0, 0.85, 0, 7.94, 1.772, 1.372 },
			{ -0.011, 7.855, 0, 8.066, 12.311, 1.284 },
		},
	},
	["env-crownhouse-wall-stone"] = {
		id = 120867865858240,
		meshes = { { 0, 6.489, 0, 7.94, 13.05, 1.132 }, { 0, 13.5, 0, 8, 1.022, 1.24 } },
	},
	["env-crownhouse-wall-timber-brace"] = {
		id = 122939851389148,
		meshes = {
			{ 0, 7.6, 0, 8, 10.8, 0.84 },
			{ 0, 0.85, 0, 7.94, 1.772, 1.372 },
			{ -0.011, 7.855, 0, 8.066, 12.311, 1.284 },
		},
	},
	["env-crownhouse-wall-timber"] = {
		id = 110413479514199,
		meshes = {
			{ 0, 7.6, 0, 8, 10.8, 0.84 },
			{ 0, 0.85, 0, 7.94, 1.772, 1.328 },
			{ -0.011, 7.855, 0, 8.066, 12.311, 1.292 },
		},
	},
	["env-crownhouse-wall-window"] = {
		id = 127525579970807, -- upload of 2026-12-29 (clear panes); 120449618281396 had amber panes and is refused
		glass = 1, -- index of the panes in meshes
		oldGlass = { 0, 7.4, 0, 4, 5.2, 0.24 }, -- the panes of the upload before 2026-12-29: opaque amber
		meshes = {
			{ 0, 7.4, 0, 4.4, 5.6, 0.24 },
			{ 0, 7.6, 0, 8, 10.8, 0.84 },
			{ 0, 0.85, 0, 7.94, 1.772, 1.35 },
			{ -0.011, 7.855, 0, 8.066, 12.311, 2.066 },
		},
	},
}

local LIB = "VR_CrownLib" -- same name as in vr_villages.luau, which measures it
local MARK = "CrownSwap" -- attribute of a new house: name of the house it replaces
local TURN = CFrame.Angles(0, math.pi, 0) -- an imported module looks to -Z, the data to +Z
local MESH_SLACK = 0.2 -- studs between an uploaded mesh and the table above
local GLASS_COLOR = Color3.fromRGB(170, 205, 225) -- window panes: same look as the glass in HideoutModels.luau
local GLASS_TRANSPARENCY = 0.6
local PLINTH = 4 -- as in vr_woodhouses.luau: the ground under a house may fall by up to 3 studs
local SWING = 9 -- studs in front of the house that the door leaf needs
local IN_HOUSE = 0.5 -- a marker so close to the old footprint belongs to the house

local function fail(message)
	return { ok = false, error = message }
end

local function vec(list)
	return Vector3.new(list[1], list[2], list[3])
end

local function mounted(name, file)
	local tools = ServerStorage:FindFirstChild("_VR_Tools")
	local module = tools and tools:FindFirstChild(name)
	if module == nil then
		error("mount tools/studio/" .. file .. " as ServerStorage._VR_Tools." .. name, 0)
	end
	return (require :: any)(module)
end

local function villagesTool()
	local villages = mounted("Villages", "vr_villages.luau")
	if villages.shared == nil or villages.shared.CROWN_STORE == nil then
		error("ServerStorage._VR_Tools.Villages is an old copy: mount the current vr_villages.luau", 0)
	end
	return villages, villages.shared
end

-- ---------------------------------------------------------------------------------------------- the village as it is

-- The children of a folder of the village and of the same folder in the output of vr_villages.
local function childrenOf(V, village, folder)
	local list = V.sortedChildren(village:FindFirstChild(folder))
	local out = village:FindFirstChild(V.OUT)
	for _, inst in V.sortedChildren(out and out:FindFirstChild(folder)) do
		table.insert(list, inst)
	end
	return list
end

local function kindOf(V, model)
	local before = model:GetAttribute("WoodSwap")
	return KITS[V.kitOf(if type(before) == "string" then { Name = before } else model) or ""]
end

local function markerIn(V, inst)
	local list = inst:GetDescendants()
	table.insert(list, inst)
	for _, child in list do
		for _, tag in V.MARKER_TAGS do
			if child:HasTag(tag) then
				return child
			end
		end
	end
	return nil
end

-- V.readBuilding, but houses of vr_woodhouses.luau say themselves where their door is: they have no DoorBeam, Step or Ramp.
local function readHouse(V, model)
	local building = V.readBuilding(model)
	local point = model:GetAttribute("DoorPoint")
	if building and typeof(point) == "Vector3" then
		building.door, building.side, building.doorFrom = point.X, if point.Z < 0 then -1 else 1, "attribute"
	end
	return building
end

-- The place of the new house, or nil, the reason why the old one stays and whether the size is the reason.
local function seat(V, house, data)
	local old = house.rect
	local w, d = data.footprint[1], data.footprint[2]
	if w > old.w + 0.05 or d > old.d + 0.05 then
		return nil,
			string.format("the new house (%.1f x %.1f) does not fit into %.1f x %.1f", w, d, old.w, old.d),
			true
	elseif house.doorFrom == "assumed" then
		return nil, "the front of the old house is unknown"
	end
	local yaw = (old.yaw + (if house.side < 0 then 180 else 0)) % 360
	local facing = V.newRect(old.x, old.z, yaw, old.w, old.d)
	local room = math.max(old.w - w, 0) / 2
	local x, z = V.toWorld(
		facing,
		math.clamp(house.side * house.door - data.doorPoint[1], -room, room),
		(old.d - d) / 2
	)
	local rect = V.newRect(x, z, yaw, w, d)
	local low, high = V.groundRange(rect)
	if low == nil then
		return nil, "wet or without ground"
	elseif high - low > V.MAX_SPREAD then
		return nil, string.format("ground differs by %.1f studs", high - low)
	end
	house.target = rect
	house.frame = CFrame.new(rect.x, high, rect.z) * CFrame.Angles(0, math.rad(yaw), 0)
	return rect, nil
end

-- Seats the first house of the row that fits and notes it as house.kind. Returns the reason why the old one stays, or nil.
local function choose(V, house, houses)
	local row = { house.mapped, table.unpack(SMALLER[house.mapped] or {}) }
	local reasons = {}
	for _, kind in row do
		local _, why, tooBig = seat(V, house, houses[kind])
		if not tooBig then
			house.kind = kind
			return why
		end
		table.insert(reasons, why)
	end
	return table.concat(reasons, "; ")
end

-- Parts of the props and effects that belong to a swapped house, and what is in the way of the new doors.
local function readContents(V, L)
	local props = {}
	for _, prop in childrenOf(V, L.village, "Props") do
		local a, b, c, d = V.bounds(prop)
		if a then
			local entry: any = { inst = prop, x = (a + b) / 2, z = (c + d) / 2 }
			entry.rect = V.newRect(entry.x, entry.z, 0, b - a, d - c)
			for _, house in L.swaps do
				local rect = house.rect
				local floor = V.newRect(rect.x, rect.z, rect.yaw, rect.w - V.EAVES, rect.d - V.EAVES)
				if entry.host == nil and V.rectDistance(floor, entry.x, entry.z) == 0 then
					entry.host = house
				end
			end
			table.insert(props, entry)
		end
		V.breathe()
	end
	-- Effects belong to a prop within 3 studs, otherwise to the nearest building within 6 (as in vr_villages).
	local effects = {}
	for _, inst in childrenOf(V, L.village, "Fx") do
		local a, b, c, d = V.bounds(inst)
		if a then
			local x, z = (a + b) / 2, (c + d) / 2
			local near, distance = nil, 3
			for _, prop in props do
				local away = V.rectDistance(prop.rect, x, z)
				if away < distance then
					near, distance = prop, away
				end
			end
			local home = near and near.host
			distance = 6
			for _, building in if near then {} else L.buildings do
				local away = V.rectDistance(building.rect, x, z)
				if away < distance then
					home, distance = building, away
				end
			end
			if home and home.frame then
				table.insert(effects, { inst = inst, host = home })
			end
		end
	end
	return props, effects
end

local function prepare(V, name)
	if not PLACES[name] then
		return nil, fail("unknown settlement " .. tostring(name))
	end
	local root = workspace:FindFirstChild(V.ROOT)
	local village = root and root:FindFirstChild(name)
	if village == nil then
		return nil, fail("workspace." .. V.ROOT .. "." .. name .. " is missing")
	end
	-- Finished work of the other tools is fine: their undo waits until this one is taken back. Unfinished work is not.
	local planned, wooden = V.recordOf(name), V.recordOf(name, V.SWAP_STORE)
	if
		(planned ~= nil) ~= (village:FindFirstChild(V.OUT) ~= nil)
		or (planned and planned:GetAttribute("State") ~= "done")
	then
		return nil, fail(name .. " is half built or half cleared by vr_villages.luau: clear it there first")
	end
	local buildings = childrenOf(V, village, "Buildings")
	if wooden then
		local found = false
		for _, model in buildings do
			found = found or model:GetAttribute("WoodSwap") ~= nil
		end
		if not found or wooden:GetAttribute("State") ~= "done" then
			return nil, fail(name .. " is half swapped by vr_woodswap.luau: clear it there first")
		end
	end
	local L: any = { name = name, village = village, store = V.CROWN_STORE, only = Enum.Material.Grass }
	L.buildings, L.swaps, L.movers, L.stored, L.cells = {}, {}, {}, {}, {}
	L.data = mounted("CrownHouseData", "crown_house_data.luau")
	local skipped, warnings = {}, {}
	for _, model in buildings do
		if model:GetAttribute(MARK) ~= nil then
			return nil, fail(name .. " has houses of this tool but no record: nothing was changed")
		end
		local mapped, building = kindOf(V, model), readHouse(V, model)
		if building then
			table.insert(L.buildings, building)
		end
		if mapped then
			local why = if building then nil else "it has no foundation"
			if building then
				local marker = markerIn(V, model)
				if marker then
					why = "the marker " .. marker.Name .. " is part of it"
				end
				for _, tag in V.MARKER_TAGS do
					for _, point in V.pointsOf(tag) do
						if why == nil and V.rectDistance(building.rect, point.x, point.z) < IN_HOUSE then
							why = "the marker " .. point.inst.Name .. " stands in it"
						end
					end
				end
				if why == nil then
					building.mapped = mapped
					why = choose(V, building, L.data.houses)
				end
			end
			if why then
				table.insert(skipped, {
					model = model.Name,
					mapped = mapped,
					kind = building and building.kind,
					why = why,
				})
			else
				table.insert(L.swaps, building)
			end
		end
		V.breathe()
	end

	-- A prop or effect that holds a marker keeps its house. Dropping a house changes who owns an effect: read again.
	local props, effects
	repeat
		local dropped = false
		props, effects = readContents(V, L)
		for _, list in { props, effects } do
			for _, entry in list do
				local at = entry.host and entry.host.frame and markerIn(V, entry.inst)
				if at then
					table.insert(skipped, {
						model = entry.host.model.Name,
						mapped = entry.host.mapped,
						kind = entry.host.kind,
						why = "the marker " .. at.Name .. " is in " .. entry.inst.Name,
					})
					table.remove(L.swaps, table.find(L.swaps, entry.host))
					entry.host.frame = nil
					dropped = true
				end
			end
		end
	until not dropped

	for _, house in L.swaps do
		table.insert(L.stored, house.model)
	end
	for _, list in { props, effects } do
		for _, entry in list do
			if entry.host then
				table.insert(L.stored, entry.inst)
			end
		end
	end
	local report: any = {
		ok = true,
		swapped = #L.swaps,
		buildings = {},
		skipped = skipped,
		warnings = warnings,
		kinds = {},
		thingsStored = #L.stored - #L.swaps,
		newInstances = 0,
		voxels = 0,
	}
	L.runs = {}
	if #L.swaps > 0 then
		local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
		for _, house in L.swaps do
			local rect = house.target
			x0, x1 = math.min(x0, rect.x), math.max(x1, rect.x)
			z0, z1 = math.min(z0, rect.z), math.max(z1, rect.z)
			local reach = (rect.w + rect.d) / 2 + V.CELL
			for ix = math.floor((rect.x - reach) / V.CELL), math.floor((rect.x + reach) / V.CELL) do
				for iz = math.floor((rect.z - reach) / V.CELL), math.floor((rect.z + reach) / V.CELL) do
					if V.rectDistance(rect, (ix + 0.5) * V.CELL, (iz + 0.5) * V.CELL) <= 3 then
						L.cells[V.cellKey(ix, iz)] = { 2, Enum.Material.LeafyGrass }
					end
				end
			end
		end
		L.site = { x = (x0 + x1) / 2, z = (z0 + z1) / 2 }
		L.plan = { radius = math.sqrt((x1 - x0) ^ 2 + (z1 - z0) ^ 2) / 2 + 45 }
		L.runs, report.voxels = V.terrainRuns(L)
	end
	for _, house in L.swaps do
		local data, rect = L.data.houses[house.kind], house.target
		local x, z = V.toWorld(rect, data.doorPoint[1], rect.d / 2 + SWING / 2)
		local swing = V.newRect(x, z, rect.yaw, SWING, SWING)
		for _, list in { props, L.buildings } do
			for _, thing in list do
				if
					thing ~= house
					and thing.host == nil
					and V.rectsOverlap(swing, thing.target or thing.rect, 0)
				then
					table.insert(
						warnings,
						house.model.Name
							.. ": "
							.. (thing.inst or thing.model).Name
							.. " is close to the new door"
					)
				end
			end
		end
		report.kinds[house.kind] = (report.kinds[house.kind] or 0) + 1
		report.newInstances += 5 + #data.boxes + 3 * #data.openables
		for _, placement in data.placements do
			report.newInstances += #ASSETS[L.data.modules[placement.module].asset].meshes
		end
		table.insert(report.buildings, {
			model = house.model.Name,
			mapped = house.mapped,
			kind = house.kind,
			doorFrom = house.doorFrom,
			x = rect.x,
			z = rect.z,
			yaw = rect.yaw,
		})
	end
	report.undoMB = #L.stored * V.BYTES_PER_INSTANCE / 1000000 + #L.runs * 4e-5
	report.estimatedMB = report.newInstances * V.BYTES_PER_INSTANCE / 1000000 + report.undoMB
	return L, report
end

-- ---------------------------------------------------------------------------------------------- modules

-- Recognises the meshes of an upload. Returns { part, offset } in the order of ASSETS, offset in the frame of the module.
local function readModule(asset, source)
	local spec, parts = ASSETS[asset], {}
	local low, high = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, part in source:GetDescendants() do
		if part:IsA("MeshPart") then
			local cf, s = part.CFrame, part.Size
			local x, y, z = cf.XVector * s.X, cf.YVector * s.Y, cf.ZVector * s.Z
			local size = Vector3.new(
				math.abs(x.X) + math.abs(y.X) + math.abs(z.X),
				math.abs(x.Y) + math.abs(y.Y) + math.abs(z.Y),
				math.abs(x.Z) + math.abs(y.Z) + math.abs(z.Z)
			)
			low, high = low:Min(cf.Position - size / 2), high:Max(cf.Position + size / 2)
			table.insert(parts, { part = part, size = size })
		end
	end
	if #parts ~= #spec.meshes then
		error(string.format("%s has %d meshes instead of %d", asset, #parts, #spec.meshes), 0)
	end
	local from, to = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, mesh in spec.meshes do
		local at, half = vec(mesh), Vector3.new(mesh[4], mesh[5], mesh[6]) / 2
		from, to = from:Min(at - half), to:Max(at + half)
	end
	-- Middle on middle and half a turn: the origin of an upload is not the origin of the module.
	local shift = CFrame.new((from + to) / 2) * TURN * CFrame.new((low + high) / -2)
	local function find(mesh)
		for _, entry in parts do
			local offset = shift * entry.part.CFrame
			if
				not entry.used
				and (offset.Position - vec(mesh)).Magnitude < MESH_SLACK
				and (entry.size - Vector3.new(mesh[4], mesh[5], mesh[6])).Magnitude < MESH_SLACK
			then
				return entry, offset
			end
		end
		return nil
	end
	local out = {}
	for index, mesh in spec.meshes do
		local entry, offset = find(mesh)
		if entry then
			entry.used = true
			out[index] = { part = entry.part, offset = offset }
		elseif index == spec.glass and find(spec.oldGlass) then
			error(
				asset
					.. " is the old upload with amber panes: set the new asset id in ASSETS of vr_crownswap.luau"
					.. " and delete the old library ServerStorage."
					.. LIB,
				0
			)
		else
			error(
				string.format(
					"%s: mesh %d is not where the kit has it (scale, turn or version?)",
					asset,
					index
				),
				0
			)
		end
	end
	return out
end

-- All modules the planned houses need, and a function that drops what was loaded for it.
local function readLibrary(L)
	local lib, loaded, modules = ServerStorage:FindFirstChild(LIB), {}, {}
	local function drop()
		for _, model in loaded do
			model:Destroy()
		end
	end
	local ok, message = pcall(function()
		for _, house in L.swaps do
			for _, placement in L.data.houses[house.kind].placements do
				local asset = L.data.modules[placement.module].asset
				if modules[asset] == nil then
					local source = lib and lib:FindFirstChild(asset)
					if lib and source == nil then
						error("module " .. asset .. " is not in ServerStorage." .. LIB, 0)
					elseif source == nil then
						local service: any = game:GetService("AssetService")
						local got, result = pcall(function()
							return service:LoadAssetAsync(ASSETS[asset].id)
						end)
						if not got or result == nil then
							error("cannot load " .. asset .. ": " .. tostring(result), 0)
						end
						source = result
						table.insert(loaded, result)
					end
					modules[asset] = readModule(asset, source)
				end
			end
		end
	end)
	if not ok then
		drop()
		error(message, 0)
	end
	return modules, drop
end

-- ---------------------------------------------------------------------------------------------- assembly

local function newChild(class, name, parent)
	local inst = Instance.new(class)
	inst.Name = name
	inst.Parent = parent
	return inst
end

local function solid(name, size, cframe, parent)
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Anchored = true
	part.CanCollide = true
	part.CanQuery = true
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Material = Enum.Material.Wood
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

local function visual(entry, frame, name, glass)
	local part = entry.part:Clone()
	part:ClearAllChildren()
	part.Name = name
	part.CFrame = frame * entry.offset
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 0
	part.Color = Color3.new(1, 1, 1) -- the colours are vertex colours
	part.Material = Enum.Material.SmoothPlastic
	if glass then
		part.Color = GLASS_COLOR
		part.Material = Enum.Material.Glass
		part.Transparency = GLASS_TRANSPARENCY
		part.CastShadow = false
	end
	return part
end

-- Same build as vr_woodhouses.assemble: HouseContainers and EldoriaDoors read these names and attributes.
local function assemble(L, modules, house)
	local id, at = house.kind, house.frame
	local data = L.data.houses[id]
	local w, d = data.footprint[1], data.footprint[2]
	local model = newChild("Model", "env-crownhouse-" .. id, nil)
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	local foundation = solid(
		"Foundation",
		Vector3.new(w - L.eaves, PLINTH, d - L.eaves),
		at * CFrame.new(0, -PLINTH / 2, 0),
		model
	)
	foundation.Transparency = 0
	foundation.Material = Enum.Material.Cobblestone
	foundation.Color = Color3.new(0.36, 0.33, 0.29)
	foundation.PivotOffset = CFrame.new(0, PLINTH / 2, 0) -- the pivot of the house lies on the ground
	model.PrimaryPart = foundation
	if data.closed then -- the open smithy is no room: no containers
		model:SetAttribute("House", "crown-" .. id)
		model:SetAttribute("ChestSpot", vec(data.chestSpot))
	end
	model:SetAttribute("Label", data.label)
	model:SetAttribute("Footprint", Vector3.new(w, data.height, d))
	model:SetAttribute("DoorPoint", vec(data.doorPoint))

	local visuals, leaves = newChild("Folder", "Visual", model), {}
	for _, placement in data.placements do
		local asset = L.data.modules[placement.module].asset
		local frame = at * CFrame.new(vec(placement.position)) * CFrame.Angles(0, math.rad(placement.yaw), 0)
		for index, entry in modules[asset] do
			local part = visual(entry, frame, placement.module .. "_" .. index, index == ASSETS[asset].glass)
			if index == ASSETS[asset].leaf then
				table.insert(leaves, part)
			else
				part.Parent = visuals
			end
		end
	end
	local collision = newChild("Folder", "Collision", model)
	for _, box in data.boxes do
		local frame = if box.xAxis
			then CFrame.fromMatrix(vec(box.position), vec(box.xAxis), vec(box.yAxis))
			else CFrame.new(vec(box.position))
		solid(box.name, vec(box.size), at * frame, collision)
	end
	local openables = newChild("Folder", "Openables", model)
	for index, record in data.openables do
		local door = newChild("Model", record.id, openables)
		door.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		door:SetAttribute("Open", false)
		door:SetAttribute("OpenAngle", record.openAngle)
		door:SetAttribute("OpenSeconds", record.openSeconds)
		door:SetAttribute("Label", record.label)
		local leaf, part = record.leaves[1], leaves[index]
		part.Name = leaf.name
		part:SetAttribute("HingeSign", leaf.hingeSign)
		part.Parent = door
		local hinge = newChild("Attachment", "Hinge", part)
		hinge.CFrame = part.CFrame:ToObjectSpace(
			at * CFrame.fromMatrix(vec(leaf.position), vec(leaf.hingeX), vec(leaf.hingeY))
		)
		solid("Collider", vec(record.collider.size), at * CFrame.new(vec(record.collider.position)), door)
		door:AddTag("EldoriaOpenable")
	end
	return model
end

local function construct(V, L, modules)
	local out = Instance.new("Folder")
	out.Name = MARK
	L.homes = {}
	L.eaves = V.EAVES
	for _, house in L.swaps do
		local old = house.model
		local model = assemble(L, modules, house)
		model.Name = (string.match(old.Name, "^(%w+)_") or "b") .. "_" .. model.Name
		model:SetAttribute("Role", old:GetAttribute("Role"))
		model:SetAttribute("GuardSite", old:GetAttribute("GuardSite"))
		model:SetAttribute(MARK, old.Name)
		model.Parent = out
		L.homes[model] = old.Parent
		V.breathe()
	end
	return out
end

-- ---------------------------------------------------------------------------------------------- apply and restore

local function newHouses(village)
	local out = {}
	for _, inst in village:GetDescendants() do
		if inst:IsA("Model") and inst:GetAttribute(MARK) ~= nil then
			table.insert(out, inst)
		end
	end
	return out
end

local function removeNew(village)
	local count = 0
	for _, model in newHouses(village) do
		count += 1 + #model:GetDescendants()
		model:Destroy()
	end
	return count
end

local function markers(V)
	local set = {}
	for _, tag in V.MARKER_TAGS do
		for _, point in V.pointsOf(tag) do
			set[point.inst] = tag
		end
	end
	return set
end

local function half(name)
	return fail(name .. ' is half swapped: restore("' .. name .. '") first')
end

local function applyLocked(name)
	local villages, V = villagesTool()
	local done = V.recordOf(name, V.CROWN_STORE)
	if done then
		local root = workspace:FindFirstChild(V.ROOT)
		local village = root and root:FindFirstChild(name)
		local whole = village and #newHouses(village) > 0 and done:GetAttribute("State") == "done"
		return if whole then { ok = true, already = true, swapped = 0 } else half(name)
	end
	local L, report = prepare(V, name)
	if L == nil or #L.swaps == 0 then
		return report
	end
	local before = villages.size()
	report.sizeBefore = before
	local function limit(size, more)
		if not size.ok then
			return "the size cannot be measured, so the hard stop cannot be checked: " .. size.error
		elseif size.total + more >= V.HARD_STOP_MB then
			return string.format(
				"the map would measure %.1f MB, the hard stop is %d MB",
				size.total + more,
				V.HARD_STOP_MB
			)
		end
		return nil
	end
	local problem = limit(before, report.estimatedMB)
	if problem then
		return fail("refused: " .. problem)
	end
	local modules, drop = readLibrary(L)
	local made, out = pcall(construct, V, L, modules)
	drop()
	if not made then
		return fail(tostring(out))
	end
	-- Now the real size of the new houses is known, still before the first change.
	local measured, newMB = V.megabytes(out)
	problem = if measured
		then limit(before, newMB + report.undoMB)
		else "the size of the new houses cannot be measured: " .. tostring(newMB)
	if problem then
		out:Destroy()
		return fail("refused: " .. problem)
	end
	report.newMB = newMB
	local record = V.writeRecord(L, L.runs)
	if record == nil then
		out:Destroy()
		return half(name)
	end
	local ok, message = pcall(function()
		local markersBefore = markers(V)
		V.store(record, L.stored, "other")
		for model, home in L.homes do
			model.Parent = home
			V.breathe()
		end
		for _, run in L.runs do
			V.swapRun(run, run[5], run[6])
		end
		-- The same loot, camp and start markers must be in the world afterwards: none stored away, none new.
		local markersAfter = markers(V)
		for _, pair in { { markersBefore, markersAfter }, { markersAfter, markersBefore } } do
			for inst, tag in pair[1] do
				if pair[2][inst] ~= tag then
					error("the marker " .. inst.Name .. " differs after the swap", 0)
				end
			end
		end
		report.sizeAfter = villages.size()
		local tooBig = limit(report.sizeAfter, 0)
		if tooBig then
			error(tooBig, 0)
		end
	end)
	out:Destroy()
	if not ok then
		local restored, undone = pcall(V.restore, name, { store = V.CROWN_STORE, remove = removeNew })
		if not restored or not undone.ok then
			return fail(
				"NOT rolled back ("
					.. tostring(if restored then undone.error else undone)
					.. "): "
					.. tostring(message)
			)
		end
		return fail("rolled back: " .. tostring(message))
	end
	record:SetAttribute("State", "done")
	return report
end

local function restoreLocked(name)
	local _, V = villagesTool()
	if V.recordOf(name, V.CROWN_STORE) == nil then
		local root = workspace:FindFirstChild(V.ROOT)
		local village = root and root:FindFirstChild(name)
		if village and #newHouses(village) > 0 then
			return fail(name .. " has houses of this tool but no record: nothing was changed")
		end
	end
	return V.restore(name, { store = V.CROWN_STORE, remove = removeNew })
end

-- ---------------------------------------------------------------------------------------------- public functions

-- work(villages, shared) with every error as a result.
local function guarded(work)
	local ok, result = pcall(function()
		local villages, V = villagesTool()
		local problem = V.guardRun()
		return if problem then fail(problem) else work(villages, V)
	end)
	return if ok then result else fail(tostring(result))
end

function M.report(name)
	return guarded(function(_, V)
		if V.recordOf(name, V.CROWN_STORE) then
			return fail(name .. ' is swapped or half swapped: restore("' .. name .. '") first')
		end
		local _, report = prepare(V, name)
		return report
	end)
end

function M.apply(name)
	return guarded(function(_, V)
		return V.withLock(applyLocked, name)
	end)
end

function M.restore(name)
	return guarded(function(_, V)
		if not PLACES[name] then
			return fail("unknown settlement " .. tostring(name))
		end
		return V.withLock(restoreLocked, name)
	end)
end

function M.size()
	return guarded(function(villages)
		return villages.size()
	end)
end

M.assets = ASSETS -- for the test
M.readModule = readModule -- for tools/studio/vr_human_village_scene.luau
M.assemble = assemble

-- For vr_crownsites.luau. L.data = crown_house_data.luau, L.eaves = EAVES of vr_villages.luau, L.swaps = houses { kind, frame }.
M.readLibrary = readLibrary -- (L) -> modules, drop; an error when a module cannot be loaded
M.assemble = assemble -- (L, modules, house) -> Model without a parent

return M
