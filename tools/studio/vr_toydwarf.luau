--[[
	Eldoria - builds the toy dwarf landscape kit ("castle in the mountain" sample layout) in a place (Studio tool, NOT
	shipped, not mapped in any project file). Works alone, in Edit mode only. Usage: docs/TOY-DWARF-ROBLOX.md.

	  local T = require(game.ServerStorage._VR_Tools.ToyDwarf)
	  T.build({ assetId = 123 })   loads the bundle, builds workspace.ToyDwarfLandscape around X = 4500, Z = -6000
	  T.build()                    builds again from the library of an earlier call; replaces the old folder
	  T.ground()                   only measures the ground
	  T.remove()                   removes the folder; T.remove({ library = true }) also ServerStorage.VR_ToyDwarfLib

	OPTIONS yaw (0 or 180: turns layout, ground footprint and fills about the middle), x, z (middle of the layout), tolerance (allowed height difference of the ground, default 1.5 studs, at most 2.5).
	Without assetId and library the bundle is taken from ServerStorage.KitToydwarf1 (import by hand).

	MOUNT   ServerStorage._VR_Tools.ToyDwarfData        = tools/studio/vr_toydwarf_data.luau
	        ServerStorage._VR_Tools.KitManifestToyDwarf = tools/studio/vr_kit_manifest_toydwarf.luau
	The library is not the VR_KitLib of vr_kitplace.luau: KitPlace.prepare() with this manifest would replace that one.

	OUTPUT  Modules (one Model per placement: Visual without collision, Collision with invisible parts, Door), Fills (plain
	visible parts: foundations, gate rooms, hall sides, mine tunnel). Doors: docs/OPENABLES.md, one Collider per gate, shut.
	The ground is one height for everything, measured with rays; terrain is never changed.
	RESULT  { ok = true, ... } or { ok = false, error = text }. A refused call leaves the place as it was.
]]

local M = {}

local ServerStorage = game:GetService("ServerStorage")

local LIB, SOURCE, BUNDLE = "VR_ToyDwarfLib", "KitToydwarf1", "eldoria-kit-toydwarf-1"
local OUTPUT = "ToyDwarfLandscape"
local TAG = "EldoriaOpenable"
local CENTRE_X, CENTRE_Z = 4500, -6000
local MAX_RESIDUAL = 0.5
local GRID = 16 -- studs between two ground rays
local MARGIN = 8 -- studs measured around the layout
local TOLERANCE, MAX_TOLERANCE = 1.5, 2.5 -- the foundations end 2.5 studs below the ground
-- The prompt sits in the middle of a leaf, about 9 studs above the floor, so the default range of 10 is too short.
local DOOR = { OpenAngle = 90, OpenSeconds = 1.2, Range = 18, Label = "Hall gate" }
local FILLS = {
	stone = Color3.new(0.5, 0.49, 0.58),
	dark = Color3.new(0.13, 0.12, 0.16),
}

-- ---------------------------------------------------------------------------------------------- helpers

local lastYield = 0
local function breathe()
	if os.clock() - lastYield > 0.03 then
		task.wait()
		lastYield = os.clock()
	end
end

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

local function readData()
	return mounted("ToyDwarfData", "vr_toydwarf_data.luau")
end

local function readManifest()
	for _, bundle in mounted("KitManifestToyDwarf", "vr_kit_manifest_toydwarf.luau").bundles do
		if bundle.name == BUNDLE then
			return bundle
		end
	end
	error("the toy dwarf manifest has no bundle " .. BUNDLE, 0)
end

local function newInstance(class, name, parent)
	local inst = Instance.new(class)
	inst.Name = name
	inst.Parent = parent
	return inst
end

-- ---------------------------------------------------------------------------------------------- library

local function loadAsset(id)
	local number = tonumber((string.gsub(tostring(id), "^rbxassetid://", "")))
	if number == nil then
		error("assetId is not a number: " .. tostring(id), 0)
	end
	local reason = "no loader"
	for _, way in { { "AssetService", "LoadAssetAsync" }, { "InsertService", "LoadAsset" } } do
		local ok, result = pcall(function()
			local service: any = game:GetService(way[1])
			return service[way[2]](service, number)
		end)
		if ok and result ~= nil then
			return result
		end
		reason = string.sub(tostring(result), 1, 160)
	end
	error("asset " .. number .. " cannot be loaded: " .. reason, 0)
end

-- Rigid transform from bundle space to the import, from the marker centres (as in vr_woodhouses.luau). Refuses another scale.
local function solve(markers, parts)
	local from, to = {}, {}
	for index, marker in markers do
		from[index] = vec(marker.center)
		to[index] = parts[marker.name].CFrame.Position
	end
	for index = 2, #from do
		local scale = (to[index] - to[1]).Magnitude / (from[index] - from[1]).Magnitude
		if math.abs(scale - 1) > 0.005 then
			error(
				string.format(
					"the bundle was imported with scale %.4f instead of 1 (import it in studs)",
					scale
				),
				0
			)
		end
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

-- A new library folder without a parent: one Model per module, the meshes in the frame of the module.
local function newLibrary(source)
	local bundle, data = readManifest(), readData()
	local parts = {}
	for _, inst in source:GetDescendants() do
		if inst:IsA("MeshPart") then
			if parts[inst.Name] then
				error("two meshes of the bundle are called " .. inst.Name, 0)
			end
			parts[inst.Name] = inst
		end
	end
	for _, list in { bundle.markers, bundle.meshes } do
		for _, mesh in list do
			if parts[mesh.name] == nil then
				error("mesh " .. mesh.name .. " is missing in the bundle", 0)
			end
		end
	end
	local toBundle = solve(bundle.markers, parts):Inverse()
	local lib, worst = Instance.new("Folder"), 0
	lib.Name = LIB
	for _, mesh in bundle.meshes do
		local at = toBundle * parts[mesh.name].CFrame
		local turn = snapped(at)
		if turn == nil then
			error("mesh " .. mesh.name .. " is turned against its bundle", 0)
		end
		local size = turn:VectorToWorldSpace(parts[mesh.name].Size)
		size = Vector3.new(math.abs(size.X), math.abs(size.Y), math.abs(size.Z))
		local residual =
			math.max((at.Position - vec(mesh.center)).Magnitude, (size - vec(mesh.size)).Magnitude)
		worst = math.max(worst, residual)
		if residual > MAX_RESIDUAL then
			error(string.format("mesh %s is %.2f studs off (mirrored or changed?)", mesh.name, residual), 0)
		end
		local part = parts[mesh.name]:Clone()
		part:ClearAllChildren()
		part.CFrame = CFrame.new(vec(mesh.center) - vec(mesh.pivot)) * turn
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Transparency = 0
		part.Color = Color3.new(1, 1, 1) -- the look is in the vertex colours
		local neon = string.find(mesh.name, "__neon", 1, true) ~= nil
		part.Material = if neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
		part.CastShadow = not neon
		part.DoubleSided = mesh.doubleSided
		local model = lib:FindFirstChild(mesh.module)
		if model == nil then
			model = newInstance("Model", mesh.module, lib)
			model.WorldPivot = CFrame.identity
		end
		part.Parent = model
		breathe()
	end
	for id in data.modules do
		if lib:FindFirstChild(id) == nil then
			error("the manifest has no module " .. id, 0)
		end
	end
	return lib, worst
end

-- The library to build from, and its difference from the manifest when it is new (it then has no parent yet).
local function library(options)
	local old = ServerStorage:FindFirstChild(LIB)
	if options.assetId == nil and old then
		return old, nil
	end
	local source
	if options.assetId ~= nil then
		source = loadAsset(options.assetId)
	else
		source = ServerStorage:FindFirstChild(SOURCE)
		if source == nil then
			error("pass assetId, or import the bundle " .. BUNDLE .. " as ServerStorage." .. SOURCE, 0)
		end
	end
	local ok, lib, worst = pcall(newLibrary, source)
	if options.assetId ~= nil then
		source:Destroy()
	end
	if not ok then
		error(lib, 0)
	end
	return lib, worst
end

-- ---------------------------------------------------------------------------------------------- ground

local function rays(ignoreWater)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { workspace:FindFirstChild(OUTPUT) }
	params.IgnoreWater = ignoreWater
	return params
end

-- One height for the whole layout: the highest point of the ground below it. Refuses holes and uneven ground.
local function measure(options)
	local data = readData()
	local x, z = options.x or CENTRE_X, options.z or CENTRE_Z
	local tolerance = options.tolerance or TOLERANCE
	if tolerance > MAX_TOLERANCE then
		error("tolerance is at most " .. MAX_TOLERANCE .. " studs: the foundations are not deeper", 0)
	end
	local yaw = options.yaw or 0
	if yaw ~= 0 and yaw ~= 180 then
		error("yaw is 0 or 180", 0)
	end
	local box = data.bounds
	-- A turn of 180 degrees about the centre mirrors the offset of the bounds in x and z.
	local sign = if yaw == 180 then -1 else 1
	local offsetX, offsetZ = sign * box.p[1], sign * box.p[3]
	local halfX, halfZ = box.s[1] / 2 + MARGIN, box.s[3] / 2 + MARGIN
	local dry, wet = rays(true), rays(false)
	local low, high, samples, water = nil, nil, 0, 0
	local stepsX, stepsZ = math.ceil(2 * halfX / GRID), math.ceil(2 * halfZ / GRID)
	for i = 0, stepsX do
		for j = 0, stepsZ do
			local from = Vector3.new(
				x + offsetX - halfX + 2 * halfX * i / stepsX,
				4000,
				z + offsetZ - halfZ + 2 * halfZ * j / stepsZ
			)
			local hit = workspace:Raycast(from, Vector3.new(0, -8000, 0), dry)
			if hit == nil then
				error(string.format("no ground at X = %.0f, Z = %.0f", from.X, from.Z), 0)
			end
			local spot = { y = hit.Position.Y, x = from.X, z = from.Z, name = hit.Instance.Name }
			low = if low == nil or spot.y < low.y then spot else low
			high = if high == nil or spot.y > high.y then spot else high
			local surface = workspace:Raycast(from, Vector3.new(0, -8000, 0), wet)
			if surface and surface.Material == Enum.Material.Water then
				water += 1
			end
			samples += 1
		end
	end
	if high.y - low.y > tolerance then
		error(
			string.format(
				"the ground is uneven: %.1f studs between %s at X = %.0f, Z = %.0f (Y = %.1f) and %s at X = %.0f, Z = %.0f (Y = %.1f); "
					.. "allowed are %.1f. Choose another x and z or level the ground.",
				high.y - low.y,
				low.name,
				low.x,
				low.z,
				low.y,
				high.name,
				high.x,
				high.z,
				high.y,
				tolerance
			),
			0
		)
	end
	return {
		baseY = high.y,
		spread = high.y - low.y,
		samples = samples,
		water = water,
		x = x,
		z = z,
		yaw = yaw,
		-- The layout itself (without the margin), for cutting a terrace.
		minX = x + offsetX - box.s[1] / 2,
		maxX = x + offsetX + box.s[1] / 2,
		minZ = z + offsetZ - box.s[3] / 2,
		maxZ = z + offsetZ + box.s[3] / 2,
	}
end

-- ---------------------------------------------------------------------------------------------- building

local function shapeFrame(shape, scale)
	local at = vec(shape.p) * scale
	if shape.x then
		return CFrame.fromMatrix(at, vec(shape.x), vec(shape.y))
	end
	return CFrame.new(at)
end

local function solid(name, shape, frame, scale, parent)
	local part = Instance.new(if shape.shape == "Wedge" then "WedgePart" else "Part")
	part.Name = name
	part.Size = vec(shape.s) * scale
	part.CFrame = frame * shapeFrame(shape, scale)
	part.Anchored = true
	part.CanCollide = true
	part.CanQuery = true
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

local function meshCopy(source, frame, scale, parent)
	local part = source:Clone()
	part.Size = source.Size * scale
	part.CFrame = frame * (source.CFrame.Rotation + source.CFrame.Position * scale)
	part.Parent = parent
	return part
end

local function suffix(name)
	return string.match(name, "__(.+)$")
end

local function buildDoor(door, source, frame, scale, parent)
	local model = newInstance("Model", "Door", parent)
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	model:SetAttribute("Open", false)
	for name, value in DOOR do
		model:SetAttribute(name, value)
	end
	for _, leaf in door.leaves do
		for _, mesh in source:GetChildren() do
			if suffix(mesh.Name) == leaf.part then
				local part = meshCopy(mesh, frame, scale, model)
				part.Name = leaf.name
				part:SetAttribute("HingeSign", leaf.sign)
				local hinge = Instance.new("Attachment")
				hinge.Name = "Hinge"
				hinge.CFrame = part.CFrame:ToObjectSpace(frame * CFrame.new(vec(leaf.hinge) * scale))
				hinge.Parent = part
			end
		end
		if model:FindFirstChild(leaf.name) == nil then
			error("the library has no mesh " .. leaf.part .. " in " .. source.Name, 0)
		end
	end
	solid("Collider", door.collider, frame, scale, model)
	model:AddTag(TAG)
end

local function place(item, module, source, frame, parent)
	local scale = item.scale or 1
	local model = newInstance("Model", item.id, parent)
	model.WorldPivot = frame
	local visual = newInstance("Folder", "Visual", model)
	local leaves = {}
	if module.door then
		for _, leaf in module.door.leaves do
			leaves[leaf.part] = true
		end
		buildDoor(module.door, source, frame, scale, model)
	end
	for _, mesh in source:GetChildren() do
		if not leaves[suffix(mesh.Name)] then
			meshCopy(mesh, frame, scale, visual)
		end
	end
	local collision = newInstance("Folder", "Collision", model)
	for _, box in module.boxes do
		solid(box.name, box, frame, scale, collision)
	end
end

local function assemble(data, lib, ground)
	local root = Instance.new("Folder")
	root.Name = OUTPUT
	root:SetAttribute("Rev", data.rev)
	root:SetAttribute("BaseY", ground.baseY)
	local origin = CFrame.new(ground.x, ground.baseY - data.ground, ground.z)
		* CFrame.Angles(0, math.rad(ground.yaw), 0)
	local modules = newInstance("Folder", "Modules", root)
	for _, item in data.layout do
		local frame = origin * CFrame.new(vec(item.p)) * CFrame.Angles(0, math.rad(item.yaw), 0)
		place(item, data.modules[item.id], lib:FindFirstChild(item.id), frame, modules)
		breathe()
	end
	local fills = newInstance("Folder", "Fills", root)
	for _, fill in data.fills do
		local part = solid(fill.name, fill, origin, 1, fills)
		part.Transparency = 0
		part.CastShadow = true
		part.Material = Enum.Material.SmoothPlastic
		part.Color = FILLS[fill.kind]
	end
	return root
end

function M.ground(options)
	return guarded(measure, options)
end

function M.build(options)
	return guarded(function(opts)
		local data = readData()
		local ground = measure(opts)
		local lib, worst = library(opts)
		local root = assemble(data, lib, ground)
		-- Nothing in the place was changed up to here.
		if lib.Parent == nil then
			local old = ServerStorage:FindFirstChild(LIB)
			if old then
				old:Destroy()
			end
			lib.Parent = ServerStorage
		end
		local previous = workspace:FindFirstChild(OUTPUT)
		if previous then
			previous:Destroy()
		end
		root.Parent = workspace
		return {
			baseY = ground.baseY,
			spread = ground.spread,
			water = ground.water, -- ground rays that met water first
			yaw = ground.yaw,
			minX = ground.minX,
			maxX = ground.maxX,
			minZ = ground.minZ,
			maxZ = ground.maxZ,
			placements = #data.layout,
			residual = worst,
			replaced = previous ~= nil,
			instances = 1 + #root:GetDescendants(),
		}
	end, options)
end

function M.remove(options)
	return guarded(function(opts)
		local root, lib = workspace:FindFirstChild(OUTPUT), ServerStorage:FindFirstChild(LIB)
		if root then
			root:Destroy()
		end
		if opts.library and lib then
			lib:Destroy()
		end
		return { removed = root ~= nil, library = opts.library == true and lib ~= nil }
	end, options)
end

return M
