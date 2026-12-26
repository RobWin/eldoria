--[[
	Eldoria - assembles the poor wooden houses (kit woodhouse) for the combined place "Vier Reiche" (Studio tool, NOT
	shipped, not mapped in any project file). vr_villages.luau calls it; it also works alone in Edit mode.

	  local W = require(game.ServerStorage._VR_Tools.WoodHouses)
	  W.check()                      are the bundle, the manifest and the data complete? writes nothing
	  W.prepare()                    ServerStorage.KitWoodhouse1  ->  ServerStorage.VR_WoodLib (one Model per module)
	  W.assemble("house-a", frame)   a new Model without a parent; frame = pivot on the ground, front = +Z
	  W.prop("hay-bales", frame)     the same for hay-bale, hay-bales, haystack, hay-cart, straw-patch
	  W.clear()                      removes ServerStorage.VR_WoodLib

	MOUNT   ServerStorage._VR_Tools.KitManifestWood = tools/studio/vr_kit_manifest_wood.luau
	        ServerStorage._VR_Tools.WoodHouseData   = tools/studio/vr_woodhouse_data.luau
	The library is not the VR_KitLib of vr_kitplace.luau: KitPlace.prepare() with this manifest would replace that one.

	HOUSE   Foundation (visible plinth below the ground line, PrimaryPart), Visual (meshes, no collision), Collision
	(invisible boxes), Openables (one Model per door or shutter, tag EldoriaOpenable, contract in docs/OPENABLES.md).
	Attributes in the frame of the house: House, Label, Footprint (w, height, d), DoorPoint, ChestSpot.
	RESULT  { ok = true, ... } or { ok = false, error = text }; assemble and prop raise an error instead.
]]

local M = {}

local ServerStorage = game:GetService("ServerStorage")

local LIB, SOURCE, BUNDLE = "VR_WoodLib", "KitWoodhouse1", "eldoria-kit-woodhouse-1"
local TAG = "EldoriaOpenable"
local MAX_RESIDUAL = 0.5
local EAVES = 2.2 -- the foundation is this much smaller than the footprint, same as in vr_villages.luau
local PLINTH = 4 -- the ground under a house may fall by up to 3 studs

-- Copy of assets/studio/trim-sheet-ids.json (only the sheets of this kit): colour, normal, roughness.
local SHEETS = {
	["Blacktusk | trim sheet"] = { "127342333705056", "74919007232022", "82821100374960" },
	["Greenvale | trim sheet"] = { "126207011386430", "134052661089823", "136156692739639" },
}

-- Chest of EldoriaLootChests.server.luau: never turned, so its box is parallel to the world axes.
local CHEST_HALF_X, CHEST_HALF_Z = 2.5, 1.75
local CHEST_LOW, CHEST_HIGH = 0.3, 3.6 -- above the floor
local CHEST_GAP = 5.5

-- ---------------------------------------------------------------------------------------------- helpers

local lastYield = 0
local function breathe()
	if os.clock() - lastYield > 0.03 then
		task.wait()
		lastYield = os.clock()
	end
end

local function fail(message)
	return { ok = false, error = message }
end

local function guardRun()
	if game:GetService("RunService"):IsRunning() then
		return "run this in Edit mode, not during a playtest"
	end
	return nil
end

local function vec(list)
	return Vector3.new(list[1], list[2], list[3])
end

local function abs(v)
	return Vector3.new(math.abs(v.X), math.abs(v.Y), math.abs(v.Z))
end

local function mounted(name, file)
	local tools = ServerStorage:FindFirstChild("_VR_Tools")
	local module = tools and tools:FindFirstChild(name)
	if module == nil then
		error("mount tools/studio/" .. file .. " as ServerStorage._VR_Tools." .. name, 0)
	end
	return (require :: any)(module)
end

local function readData()
	return mounted("WoodHouseData", "vr_woodhouse_data.luau")
end

local function readManifest()
	for _, bundle in mounted("KitManifestWood", "vr_kit_manifest_wood.luau").bundles do
		if bundle.name == BUNDLE then
			return bundle
		end
	end
	error("the wood manifest has no bundle " .. BUNDLE, 0)
end

local function houseOf(id)
	local house = readData().houses[id]
	if house == nil then
		error("unknown wooden house " .. tostring(id), 0)
	end
	return house
end

local function propOf(id)
	local prop = readData().props[id]
	if prop == nil then
		error("unknown hay prop " .. tostring(id), 0)
	end
	return prop
end

-- ---------------------------------------------------------------------------------------------- library

-- Rigid transform from bundle space to the place, from the marker centres (as in vr_kitplace.luau).
local function solve(markers, parts)
	local from, to = {}, {}
	for index, marker in markers do
		from[index] = vec(marker.center)
		to[index] = parts[marker.name].CFrame.Position
	end
	local function basis(p)
		local x = (p[2] - p[1]).Unit
		local z = x:Cross(p[3] - p[1]).Unit
		return CFrame.fromMatrix(Vector3.zero, x, z:Cross(x), z)
	end
	local turn = basis(to) * basis(from):Inverse()
	local shift = Vector3.zero
	for index in from do
		shift += (to[index] - turn * from[index]) / #from
	end
	return CFrame.new(shift) * turn
end

-- Rotation snapped to whole quarter turns, or nil when it is anything else.
local function snapped(cf)
	local axes = {}
	for index, axis in { cf.XVector, cf.YVector, cf.ZVector } do
		local round = Vector3.new(math.round(axis.X), math.round(axis.Y), math.round(axis.Z))
		if (axis - round).Magnitude > 0.02 then
			return nil
		end
		axes[index] = round
	end
	return CFrame.fromMatrix(Vector3.zero, axes[1], axes[2], axes[3])
end

-- Compares the imported bundle with the manifest. Returns { { mesh, part, turn } } and the largest offset; only reads.
local function readSource()
	local bundle, data = readManifest(), readData()
	local source = ServerStorage:FindFirstChild(SOURCE)
	if source == nil then
		error("ServerStorage." .. SOURCE .. " is missing: import the bundle " .. BUNDLE, 0)
	end
	local parts = {}
	for _, inst in source:GetDescendants() do
		if inst:IsA("MeshPart") then
			if parts[inst.Name] then
				error(SOURCE .. ": two meshes are called " .. inst.Name, 0)
			end
			parts[inst.Name] = inst
		end
	end
	for _, list in { bundle.markers, bundle.meshes } do
		for _, mesh in list do
			if parts[mesh.name] == nil then
				error(SOURCE .. ": mesh " .. mesh.name .. " is missing", 0)
			end
		end
	end
	local toBundle = solve(bundle.markers, parts):Inverse()
	local worst, found, modules = 0, {}, {}
	for _, list in { bundle.markers, bundle.meshes } do
		for _, mesh in list do
			local part = parts[mesh.name]
			local at = toBundle * part.CFrame
			local residual = (at.Position - vec(mesh.center)).Magnitude
			worst = math.max(worst, residual)
			if residual > MAX_RESIDUAL then
				error(
					string.format(
						"%s: %s is %.2f studs off (scale or mirroring?)",
						SOURCE,
						mesh.name,
						residual
					),
					0
				)
			end
			local turn = snapped(at)
			if turn == nil then
				error(SOURCE .. ": " .. mesh.name .. " is turned against its bundle", 0)
			end
			local size = abs(turn:VectorToWorldSpace(part.Size))
			if (size - vec(mesh.size)).Magnitude > MAX_RESIDUAL then
				error(string.format("%s: %s has size %s", SOURCE, mesh.name, tostring(size)), 0)
			end
			if mesh.module then
				if mesh.sheet and SHEETS[mesh.sheet] == nil then
					error("no texture ids for the sheet " .. mesh.sheet, 0)
				end
				modules[mesh.module] = true
				table.insert(found, { mesh = mesh, part = part, turn = turn })
			end
		end
	end
	local function need(asset)
		if not modules[asset] then
			error("the manifest has no module " .. asset, 0)
		end
	end
	for _, house in data.houses do
		need(house.asset)
		for _, openable in house.openables do
			for _, leaf in openable.leaves do
				need(leaf.asset)
			end
		end
	end
	for _, prop in data.props do
		need(prop.asset)
	end
	return found, worst
end

function M.check()
	local ok, found, worst = pcall(readSource)
	if not ok then
		return fail(tostring(found))
	end
	return { ok = true, meshes = #found, residual = worst }
end

function M.prepare()
	local problem = guardRun()
	if problem then
		return fail(problem)
	end
	local ok, found, worst = pcall(readSource)
	if not ok then
		return fail(tostring(found))
	end
	local lib, models, modules = Instance.new("Folder"), {}, 0
	lib.Name = LIB
	for _, entry in found do
		local mesh = entry.mesh
		local model = models[mesh.module]
		if model == nil then
			model = Instance.new("Model")
			model.Name = mesh.module
			model.WorldPivot = CFrame.identity
			model.Parent = lib
			models[mesh.module] = model
			modules += 1
		end
		local part = entry.part:Clone()
		part:ClearAllChildren()
		part.CFrame = CFrame.new(vec(mesh.center) - vec(mesh.pivot)) * entry.turn
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Transparency = 0
		part.Color = Color3.new(mesh.color[1], mesh.color[2], mesh.color[3])
		part.Material = if mesh.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
		part.DoubleSided = mesh.doubleSided
		part.CastShadow = not mesh.doubleSided -- loose straw
		if mesh.sheet then
			local ids = SHEETS[mesh.sheet]
			local look = Instance.new("SurfaceAppearance")
			look.ColorMap = "rbxassetid://" .. ids[1]
			look.NormalMap = "rbxassetid://" .. ids[2]
			look.RoughnessMap = "rbxassetid://" .. ids[3]
			look.Parent = part
		end
		part.Parent = model
		breathe()
	end
	M.clear()
	lib.Parent = ServerStorage
	return {
		ok = true,
		modules = modules,
		meshes = #found,
		residual = worst,
		instances = 1 + #lib:GetDescendants(),
	}
end

function M.clear()
	local lib = ServerStorage:FindFirstChild(LIB)
	if lib then
		lib:Destroy()
	end
	return { ok = true, removed = lib ~= nil }
end

-- ---------------------------------------------------------------------------------------------- assembly

-- Clones of the meshes of one module, its pivot at `frame`.
local function meshes(asset, frame, parent)
	local lib = ServerStorage:FindFirstChild(LIB)
	local model = lib and lib:FindFirstChild(asset)
	if model == nil then
		error("module " .. asset .. " is not in ServerStorage." .. LIB .. ": run prepare()", 0)
	end
	local out = {}
	for _, source in model:GetChildren() do
		local part = source:Clone()
		part.CFrame = frame * source.CFrame
		part.Parent = parent
		table.insert(out, part)
	end
	return out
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

local function boxFrame(box)
	if box.xAxis then
		return CFrame.fromMatrix(vec(box.position), vec(box.xAxis), vec(box.yAxis))
	end
	return CFrame.new(vec(box.position))
end

local function newFolder(name, parent)
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

local function newModel(name, parent)
	local model = Instance.new("Model")
	model.Name = name
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	model.Parent = parent
	return model
end

local function buildOpenable(openable, frame, parent)
	local model = newModel(openable.id, parent)
	model:SetAttribute("Open", false)
	model:SetAttribute("OpenAngle", openable.openAngle)
	model:SetAttribute("OpenSeconds", openable.openSeconds)
	model:SetAttribute("Label", openable.label)
	for _, leaf in openable.leaves do
		local at = CFrame.new(vec(leaf.position)) * CFrame.Angles(0, math.rad(leaf.yaw), 0)
		local hinge = frame * CFrame.fromMatrix(vec(leaf.position), vec(leaf.hingeX), vec(leaf.hingeY))
		for index, part in meshes(leaf.asset, frame * at, model) do
			part.Name = if index == 1 then leaf.name else leaf.name .. "_" .. index
			part:SetAttribute("HingeSign", leaf.hingeSign)
			local attachment = Instance.new("Attachment")
			attachment.Name = "Hinge"
			attachment.CFrame = part.CFrame:ToObjectSpace(hinge)
			attachment.Parent = part
		end
	end
	local collider = openable.collider
	solid("Collider", vec(collider.size), frame * CFrame.new(vec(collider.position)), model)
	model:AddTag(TAG)
	return model
end

function M.assemble(id, frame)
	local house = houseOf(id)
	local at = frame or CFrame.identity
	local model = newModel(house.asset, nil)
	local w, d = house.footprint[1], house.footprint[2]
	local foundation = solid(
		"Foundation",
		Vector3.new(w - EAVES, PLINTH, d - EAVES),
		at * CFrame.new(0, -PLINTH / 2, 0),
		model
	)
	foundation.Transparency = 0
	foundation.Material = Enum.Material.Cobblestone
	foundation.Color = Color3.new(0.36, 0.33, 0.29)
	foundation.PivotOffset = CFrame.new(0, PLINTH / 2, 0) -- the pivot of the house lies on the ground
	model.PrimaryPart = foundation
	model:SetAttribute("House", id)
	model:SetAttribute("Label", house.label)
	model:SetAttribute("Footprint", Vector3.new(w, house.height, d))
	model:SetAttribute("DoorPoint", vec(house.doorPoint))
	model:SetAttribute("ChestSpot", vec(house.chestSpot))
	meshes(house.asset, at, newFolder("Visual", model))
	local collision = newFolder("Collision", model)
	for _, box in house.boxes do
		solid(box.name, vec(box.size), at * boxFrame(box), collision)
	end
	local openables = newFolder("Openables", model)
	for _, openable in house.openables do
		buildOpenable(openable, at, openables)
	end
	breathe()
	return model
end

function M.prop(id, frame)
	local prop = propOf(id)
	local at = frame or CFrame.identity
	local model = newModel(prop.asset, nil)
	model.WorldPivot = at
	model:SetAttribute("Footprint", Vector3.new(prop.footprint[1], 0, prop.footprint[2]))
	meshes(prop.asset, at, newFolder("Visual", model))
	local collision = newFolder("Collision", model)
	for _, box in prop.boxes do
		solid(box.name, vec(box.size), at * boxFrame(box), collision)
	end
	breathe()
	return model
end

-- ---------------------------------------------------------------------------------------------- facts for a planner

-- Every house, sorted: { id, asset, w, d, doorX, doorZ }.
function M.houses()
	local out = {}
	for id, house in readData().houses do
		table.insert(out, {
			id = id,
			asset = house.asset,
			w = house.footprint[1],
			d = house.footprint[2],
			doorX = house.doorPoint[1],
			doorZ = house.doorPoint[3],
		})
	end
	table.sort(out, function(a, b)
		return a.id < b.id
	end)
	return out
end

function M.propSize(id)
	local prop = propOf(id)
	return prop.footprint[1], prop.footprint[2]
end

-- Instances that assemble(id) or prop(id) will make, from the manifest.
function M.count(id)
	local perModule = {}
	for _, mesh in readManifest().meshes do
		perModule[mesh.module] = (perModule[mesh.module] or 0) + (if mesh.sheet then 2 else 1)
	end
	local data = readData()
	local house = data.houses[id]
	if house == nil then
		local prop = propOf(id)
		return 3 + perModule[prop.asset] + #prop.boxes
	end
	local count = 5 + perModule[house.asset] + #house.boxes
	for _, openable in house.openables do
		count += 2
		for _, leaf in openable.leaves do
			count += perModule[leaf.asset] * 3 / 2 -- mesh, surface, hinge
		end
	end
	return count
end

-- Do two flat rectangles { x, z, hx, hz, c, s } overlap? c, s = cosine and sine of the turn about +Y.
local function flatOverlap(a, b)
	for _, axis in { { a.c, -a.s }, { a.s, a.c }, { b.c, -b.s }, { b.s, b.c } } do
		local function reach(r)
			return r.hx * math.abs(axis[1] * r.c - axis[2] * r.s)
				+ r.hz * math.abs(axis[1] * r.s + axis[2] * r.c)
		end
		if math.abs((b.x - a.x) * axis[1] + (b.z - a.z) * axis[2]) >= reach(a) + reach(b) then
			return false
		end
	end
	return true
end

-- Floor point for a loot chest in a house that is turned by yaw degrees: the chest spot of the data or the nearest
-- place where the never-turned chest touches neither walls nor furniture and leaves the door free. nil when full.
-- taken: points of this function that are already used.
function M.chestPoint(id, yaw, taken)
	local house = houseOf(id)
	local spot = vec(house.chestSpot)
	local blocked, floor = {}, nil
	local function block(x, z, hx, hz)
		table.insert(blocked, { x = x, z = z, hx = hx, hz = hz, c = 1, s = 0 })
	end
	local function read(box)
		local cf, size = boxFrame(box), vec(box.size)
		local half = (abs(cf.XVector) * size.X + abs(cf.YVector) * size.Y + abs(cf.ZVector) * size.Z) / 2
		local p = cf.Position
		if box.name == "floor" then
			floor = { x = p.X, z = p.Z, hx = half.X, hz = half.Z }
		elseif p.Y + half.Y > spot.Y + CHEST_LOW and p.Y - half.Y < spot.Y + CHEST_HIGH then
			block(p.X, p.Z, half.X, half.Z)
		end
	end
	for _, box in house.boxes do
		read(box)
	end
	for _, openable in house.openables do
		read(openable.collider)
		if string.sub(openable.id, 1, 4) == "door" then
			local at, size = openable.collider.position, openable.collider.size
			block(at[1], at[3] - 2.5, size[1] / 2 - 1, 2.5) -- the way in
		end
	end
	if floor == nil then
		error(id .. " has no floor box", 0)
	end
	local a = math.rad(-yaw)
	local c, s = math.cos(a), math.sin(a)
	local function free(x, z)
		local chest = { x = x, z = z, hx = CHEST_HALF_X, hz = CHEST_HALF_Z, c = c, s = s }
		local hx = CHEST_HALF_X * math.abs(c) + CHEST_HALF_Z * math.abs(s)
		local hz = CHEST_HALF_X * math.abs(s) + CHEST_HALF_Z * math.abs(c)
		if math.abs(x - floor.x) + hx > floor.hx or math.abs(z - floor.z) + hz > floor.hz then
			return false
		end
		for _, point in taken or {} do
			if (point.X - x) ^ 2 + (point.Z - z) ^ 2 < CHEST_GAP ^ 2 then
				return false
			end
		end
		for _, rect in blocked do
			if flatOverlap(chest, rect) then
				return false
			end
		end
		return true
	end
	local best, distance = nil, math.huge
	for i = -40, 40 do
		for k = -40, 40 do
			local x, z = spot.X + i * 0.5, spot.Z + k * 0.5
			local away = i * i + k * k
			if away < distance and free(x, z) then
				best, distance = Vector3.new(x, spot.Y, z), away
			end
		end
	end
	return best
end

return M
