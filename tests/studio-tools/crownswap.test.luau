-- Run: lune run tests/studio-tools/crownswap.test.luau
-- Dry run of tools/studio/vr_crownswap.luau with the real vr_villages, vr_woodswap, vr_woodhouses and house data on a made-up
-- Muehlfurt. The uploads are stand-ins built from the mesh table of the tool. Not covered: the real uploads (turn, scale, access),
-- the real village, looks, doors in play, real sizes in MB.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("crownswap")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum
local NAME = "village_muehlfurt"
local CX, CZ = -1500, 2500

local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local storage = place:GetService("ServerStorage")
Instance.new("Terrain").Parent = workspace

-- ---------------------------------------------------------------------------------------------- engine stand-ins

local voxels: { [string]: any } = {}
local function baseMaterial(_: number, _: number): any
	return Enum.Material.Grass
end
local function voxelAt(ix: number, iy: number, iz: number): any
	local set = voxels[ix .. "," .. iy .. "," .. iz]
	return set or (if iy < 2 then baseMaterial(ix, iz) else Enum.Material.Air)
end

-- Vertical rays meet terrain at y = 8 with a steep bank under b15, others the parts of the filter.
roblox.implementMethod("WorldRoot", "Raycast", function(_, from, way, params)
	if way.Y ~= 0 then
		local x, z = from.X - CX, from.Z - CZ
		local bank = if math.abs(x) < 25 and math.abs(z) < 25 then math.max(0, x) * 0.5 else 0
		return {
			Position = Vector3.new(from.X, 8 + bank, from.Z),
			Material = baseMaterial(math.floor(from.X / 4), math.floor(from.Z / 4)),
		}
	end
	for _, root in params.FilterDescendantsInstances do
		for _, part in root:GetDescendants() do
			if part:IsA("BasePart") then
				local inverse = part.CFrame:Inverse()
				for k = 0, 20 do
					local p = inverse * (from + way * (k / 20))
					local half = part.Size / 2
					if math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z then
						return { Position = from }
					end
				end
			end
		end
	end
	return nil
end)
roblox.implementMethod("Terrain", "ReadVoxels", function(_, region)
	local materials, occupancy = {}, {}
	for ix = region.low.X / 4, region.high.X / 4 - 1 do
		local plane, amounts = {}, {}
		for iy = region.low.Y / 4, region.high.Y / 4 - 1 do
			local row, values = {}, {}
			for iz = region.low.Z / 4, region.high.Z / 4 - 1 do
				local material = voxelAt(ix, iy, iz)
				table.insert(row, material)
				table.insert(values, if material == Enum.Material.Air then 0 else 1)
			end
			table.insert(plane, row)
			table.insert(amounts, values)
		end
		table.insert(materials, plane)
		table.insert(occupancy, amounts)
	end
	return materials, occupancy
end)
local swapsLeft = math.huge -- the engine "stops" after this many calls
local onReplace: (() -> ())? = nil -- a test hook that runs on every call
roblox.implementMethod("Terrain", "ReplaceMaterial", function(_, region, resolution, from, to)
	assert(resolution == 4, "resolution must be 4")
	if onReplace then
		onReplace()
	end
	swapsLeft -= 1
	assert(swapsLeft >= 0, "stopped by the test")
	for ix = region.low.X / 4, region.high.X / 4 - 1 do
		for iy = region.low.Y / 4, region.high.Y / 4 - 1 do
			for iz = region.low.Z / 4, region.high.Z / 4 - 1 do
				if voxelAt(ix, iy, iz) == from then
					voxels[ix .. "," .. iy .. "," .. iz] = to
				end
			end
		end
	end
end)
-- Sizes in MB: the terrain, the new houses on their own and in the village; the stand-in can also fail like the engine does.
local terrainMB, newMB, builtMB, serializeFails = 50, 1, 1, ""
local measured: { [string]: boolean } = {}
roblox.implementMethod("SerializationService", "SerializeInstancesAsync", function(_, list)
	local inst = list[1]
	assert(inst.Name ~= serializeFails, "cannot serialize")
	measured[inst.Name] = true
	local size = 0
	if inst:IsA("Terrain") then
		size = terrainMB
	elseif inst.Name == "CrownSwap" then
		size = newMB
	elseif inst.Name == "VierReiche" then
		for _, child in inst:GetDescendants() do
			size = if child:GetAttribute("CrownSwap") then builtMB else size
		end
	end
	return buffer.create(math.floor(size * 1000000))
end)
local running = false
roblox.implementMethod("RunService", "IsRunning", function()
	return running
end)
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)
-- The tool never moves a pivot, it only reads them.
roblox.implementMethod("PVInstance", "GetPivot", function(self)
	local main = if self:IsA("Model")
		then self.PrimaryPart or self:FindFirstChildWhichIsA("BasePart", true)
		else self
	return main.CFrame * main.PivotOffset
end)
-- Lune's own tag methods work on instances; the service only needs the search.
local tags = {}
function tags.GetTagged(_, tag: string): { any }
	local out = {}
	for _, inst in workspace:GetDescendants() do
		if inst:HasTag(tag) then
			table.insert(out, inst)
		end
	end
	return out
end

local mounted: { [string]: any } = {} -- what require(ModuleScript) returns, by name
local function load(path: string, patch: ((string) -> string)?): any
	local source = fs.readFile(path)
	return luau.load(if patch then patch(source) else source, {
		debugName = path,
		environment = {
			game = place,
			tags = tags,
			workspace = workspace,
			Instance = Instance,
			CFrame = CFrame,
			Vector3 = Vector3,
			Color3 = roblox.Color3,
			Enum = Enum,
			require = function(module)
				return mounted[module.Name]
			end,
			RaycastParams = {
				new = function()
					return {}
				end,
			},
			Region3 = {
				new = function(low, high)
					return { low = low, high = high }
				end,
			},
			task = {
				wait = function() end,
			},
		},
		injectGlobals = true,
	})()
end

local function mountFile(name: string, file: string)
	mounted[name] = load("tools/studio/" .. file .. ".luau", function(source)
		return (string.gsub(source, 'game:GetService%("CollectionService"%)', "tags"))
	end)
end
local swap = load("tools/studio/vr_crownswap.luau")
local woodswap = load("tools/studio/vr_woodswap.luau")

-- The uploads: meshes with other names and another origin, looking to -Z.
local loads, brokenAsset, unturned = 0, "", false
local function upload(asset: string): any
	local model = Instance.new("Model")
	model.Name = asset
	local base = CFrame.new(7, -3, 11) * CFrame.Angles(0, if unturned then 0 else math.pi, 0)
	for index, mesh in swap.assets[asset].meshes do
		local copy = Instance.new("MeshPart")
		copy.Name = "Mesh" .. index
		copy.Size = Vector3.new(mesh[4], mesh[5], mesh[6])
		copy.CFrame = base * CFrame.new(mesh[1], mesh[2], mesh[3])
		copy.Parent = model
	end
	return model
end
roblox.implementMethod("AssetService", "LoadAssetAsync", function(_, id)
	loads += 1
	for asset, entry in swap.assets do
		if entry.id == id then
			assert(asset ~= brokenAsset, "no access")
			return upload(asset)
		end
	end
	error("unknown asset " .. id)
end)

-- ---------------------------------------------------------------------------------------------- the place

local function folder(name: string, parent: any): any
	local out = Instance.new("Folder")
	out.Name = name
	out.Parent = parent
	return out
end
local function part(name: string, size: any, frame: any, parent: any): any
	local out = Instance.new("Part")
	out.Name = name
	out.Size = size
	out.CFrame = frame
	out.Anchored = true
	out.Parent = parent
	return out
end

-- id, kit, x, z (from the centre), yaw, w, d, x of the door, side of the door (0: none)
local HOUSES = {
	"b01|env-hum-village-cottage|-150|-100|10|29.5|26|0|1",
	"b02|env-hum-log-house|-50|-100|90|29.5|26|8|1",
	"b03|env-hum-stone-cottage|50|-100|180|28|28|0|1",
	"b04|env-hum-long-house|150|-100|0|41.5|19|0|1",
	"b05|env-hum-village-storehouse|-50|100|75|35.6|31|-3|-1",
	"b06|env-hum-village-farmhouse|50|100|30|45.5|32|0|1", -- barrel and smoke in it
	"b07|placeholder-hum-smithy|150|100|0|28|24|0|1",
	"b08|env-greenvale-house-walkable|-150|100|0|50|38|0|1",
	"b11|env-hum-village-cottage|-150|0|0|29.5|26|0|1", -- loot marker in it
	"b12|env-hum-village-cottage|-100|0|0|29.5|26|0|1", -- camp marker is part of it
	"b13|env-hum-long-house|-50|0|0|41.5|19|0|0", -- no door
	"b14|env-hum-village-cottage|50|0|0|29.5|26|0|1", -- a prop in it holds a marker
	"b15|env-hum-village-cottage|0|0|0|29.5|26|0|1", -- on a steep bank
	"b16|env-hum-log-house|100|0|0|16|16|0|1", -- too small
}

local root, village
local function buildPlace()
	root = folder("VierReiche", workspace)
	village = Instance.new("Model")
	village.Name = NAME
	village.Parent = root
	local buildings, props = folder("Buildings", village), folder("Props", village)
	local markers, fx = folder("Markers", village), folder("Fx", village)
	local function house(row: string, parent: any)
		local f = string.split(row, "|")
		local n = {}
		for i = 3, 9 do
			n[i] = tonumber(f[i]) :: number
		end
		local model = Instance.new("Model")
		model.Name = f[1] .. "_" .. f[2]
		model:SetAttribute("Role", "role-" .. f[1])
		model.Parent = parent
		local frame = CFrame.new(CX + n[3], 8.4, CZ + n[4]) * CFrame.Angles(0, math.rad(n[5]), 0)
		part("Foundation", Vector3.new(n[6] - 2.2, 2, n[7] - 2.2), frame * CFrame.new(0, -1.35, 0), model)
		if n[9] ~= 0 then
			local at = CFrame.new(n[8], 8.3, n[9] * (n[7] / 2 - 2))
			part("DoorBeam", Vector3.new(7, 0.8, 2), frame * at, model)
		end
		part("Wall", Vector3.new(n[6] - 4, 10, 1), frame * CFrame.new(0, 5, 0), model)
		model:AddTag("EldoriaFx")
	end
	for _, row in HOUSES do
		house(row, buildings)
	end
	-- Two houses of the wood swap and one clone of vr_villages.
	for _, row in
		{
			{ "b09", "house-a", "env-hum-log-house", -150 },
			{ "b10", "house-b", "env-hum-village-farmhouse", 50 },
		}
	do
		local at = CFrame.new(CX + (row[4] :: number), 8, CZ + 200) * CFrame.Angles(0, math.rad(40), 0)
		local model = mounted.WoodHouses.assemble(row[2], at)
		model.Name = row[1] .. "_" .. model.Name
		model:SetAttribute("WoodSwap", row[1] .. "_" .. row[3])
		model.Parent = buildings
	end
	house("s01|env-hum-stone-cottage|150|200|0|28|28|0|1", folder("Buildings", folder("Kirchdorf", village)))
	local function prop(name: string, x: number, z: number): any
		local model = Instance.new("Model")
		model.Name = name
		model.Parent = props
		part("Body", Vector3.new(3, 3, 3), CFrame.new(CX + x, 9.5, CZ + z), model)
		return model
	end
	prop("p001_barrel", 50, 98) -- in b06
	prop("p002_well", 0, 60)
	prop("p003_cart", 150, 120) -- in front of b07
	part("Pin", Vector3.one, CFrame.new(CX + 50, 9, CZ + 30), prop("p004_shelf", 50, -28)):AddTag(
		"LootContainer"
	)
	part("Rauch", Vector3.one, CFrame.new(CX + 52, 30, CZ + 104), fx) -- above b06
	part("Fackel", Vector3.one, CFrame.new(CX, 14, CZ + 60), fx)
	local function marker(name: string, tag: string, x: number, z: number, parent: any)
		part(name, Vector3.new(4, 1, 4), CFrame.new(CX + x, 9.4, CZ + z), parent):AddTag(tag)
	end
	marker("inn_loot", "LootContainer", -150, 3, markers)
	marker("yard_loot", "LootContainer", 0, 80, markers)
	marker("camp", "EnemyCamp", -100, 60, buildings:FindFirstChild("b12_env-hum-village-cottage"))
	buildings:FindFirstChild("b07_placeholder-hum-smithy"):SetAttribute("GuardSite", "forge")
end

-- Exact text of everything in the place, the voxels included.
local function snapshot(): { [string]: string }
	local out, seen = {}, {}
	for _, inst in workspace:GetDescendants() do
		local path = inst:GetFullName()
		local text = inst.ClassName
		if inst:IsA("BasePart") and not inst:IsA("Terrain") then
			local list = { inst.CFrame:GetComponents() }
			for i, value in list do
				list[i] = string.format("%.9g", value) :: any
			end
			text ..= table.concat(list :: any, ",") .. tostring(inst.Size)
		end
		local list = inst:GetTags()
		table.sort(list)
		text ..= table.concat(list, " ") .. tostring(inst:GetAttribute("GuardSite")) .. tostring(
			inst:GetAttribute("Role")
		)
		seen[path] = seen[path] or {}
		table.insert(seen[path], text)
	end
	for path, list in seen do
		table.sort(list) -- order of equal names may change, their number and places may not
		out[path] = table.concat(list, "|")
	end
	for key, material in voxels do
		local n = string.split(key, ",")
		if material ~= baseMaterial(tonumber(n[1]) :: number, tonumber(n[3]) :: number) then
			out["voxel " .. key] = material.Name
		end
	end
	return out
end
local function difference(a: any, b: any): string?
	for key, value in a do
		if b[key] ~= value then
			return key .. ": " .. value .. " / " .. tostring(b[key])
		end
	end
	for key in b do
		if a[key] == nil then
			return key .. " is new"
		end
	end
	return nil
end

local function storageNames(): string
	local names = {}
	for _, child in storage:GetChildren() do
		table.insert(names, child.Name)
	end
	table.sort(names)
	return table.concat(names, ",")
end
local function says(result: any, text: string): boolean
	return result.ok == false and string.find(result.error, text, 1, true) ~= nil
end
local function named(id: string): any
	for _, model in village:GetDescendants() do
		if model:IsA("Model") and string.sub(model.Name, 1, 4) == id .. "_" then
			return model
		end
	end
	return nil
end

-- ---------------------------------------------------------------------------------------------- mounting

check("the missing module is named", says(swap.report(NAME), "vr_villages.luau"))
local toolFolder = folder("_VR_Tools", storage)
for name, file in
	{
		Villages = "vr_villages",
		WoodHouses = "vr_woodhouses",
		KitManifestWood = "vr_kit_manifest_wood",
		WoodHouseData = "vr_woodhouse_data",
		CrownHouseData = "crown_house_data",
	}
do
	local module = Instance.new("ModuleScript")
	module.Name = name
	module.Parent = toolFolder
	mountFile(name, file)
end
local villages, data = mounted.Villages, mounted.CrownHouseData
local shared = villages.shared
mounted.Villages = { shared = { recordOf = shared.recordOf } }
check(
	"an old copy of vr_villages is refused",
	says(swap.apply(NAME), "old copy") and says(woodswap.clear(NAME), "old copy")
)
mounted.Villages = villages
do
	local kit = Instance.new("Model")
	kit.Name = "KitWoodhouse1"
	for _, list in { mounted.KitManifestWood.bundles[1].markers, mounted.KitManifestWood.bundles[1].meshes } do
		for _, mesh in list do
			local copy = Instance.new("MeshPart")
			copy.Name = mesh.name
			copy.Size = Vector3.new(table.unpack(mesh.size))
			copy.CFrame = CFrame.new(Vector3.new(table.unpack(mesh.center)))
			copy.Parent = kit
		end
	end
	kit.Parent = storage
	assert(mounted.WoodHouses.prepare().ok)
	buildPlace()
	mounted.WoodHouses.clear()
end
check(
	"no settlement, no village",
	says(swap.report("castle_lumenhold"), "unknown")
		and says(swap.report("village_koenigsbruecke"), "is missing")
)
running = true
check("nothing in a playtest", says(swap.apply(NAME), "playtest") and says(swap.restore(NAME), "playtest"))
running = false

-- The ids of the tool are the ids of the catalogue, and every module of the data is known.
local catalogue, wrongId, modules = fs.readFile("assets/catalog/roblox-model-ids-crown.md"), nil, 0
for asset, entry in swap.assets do
	modules += 1
	if
		not string.find(catalogue, "| " .. asset .. " | " .. string.format("%d", entry.id) .. " |", 1, true)
	then
		wrongId = asset
	end
end
check("asset ids match the catalogue", wrongId == nil and modules == 11, wrongId)
for name, entry in data.modules do
	check("module " .. name, swap.assets[entry.asset] ~= nil)
end

-- ---------------------------------------------------------------------------------------------- report

check("output of vr_villages without a record", says(swap.report(NAME), "half built"))
local planned = folder(NAME, folder("VR_Villages", storage))
planned:SetAttribute("State", "building")
check("a half built village", says(swap.apply(NAME), "half built"))
planned:SetAttribute("State", "done")
local wooden = folder(NAME, folder("VR_WoodSwap", storage))
check("a half swapped village", says(swap.apply(NAME), "half swapped"))
wooden:SetAttribute("State", "done")

local before, storageBefore = snapshot(), storageNames()
local plan = swap.report(NAME)
check("report", plan.ok, plan.error)
check(
	"report writes and loads nothing",
	difference(before, snapshot()) == nil and storageNames() == storageBefore and loads == 0
)
local KIND = {
	b01 = "hut",
	b02 = "hut",
	b03 = "hut",
	b04 = "barn",
	b05 = "barn",
	b06 = "barn",
	b07 = "smithy",
	b09 = "hut",
	s01 = "hut",
}
local seen = 0
for _, row in plan.buildings or {} do
	local id = string.sub(row.model, 1, 3)
	seen += 1
	check(id .. " becomes a " .. row.kind, KIND[id] == row.kind, KIND[id])
end
check("nine houses are swapped", seen == 9 and plan.swapped == 9, seen)
local WHY = {
	b10 = "does not fit",
	b11 = "inn_loot stands in it",
	b12 = "camp is part of it",
	b13 = "front of the old house",
	b14 = "Pin is in p004_shelf", -- the marker itself is outside
	b15 = "ground differs",
	b16 = "does not fit",
}
local kept = 0
for _, row in plan.skipped or {} do
	local id = string.sub(row.model, 1, 3)
	kept += 1
	check(id .. " stays", WHY[id] ~= nil and string.find(row.why, WHY[id], 1, true) ~= nil, row.why)
end
check("seven stay with a reason", kept == 7, kept)
check(
	"the cart in front of the smithy door is reported",
	#plan.warnings == 1 and string.find(plan.warnings[1], "p003_cart", 1, true) ~= nil,
	plan.warnings[1]
)

-- ---------------------------------------------------------------------------------------------- apply

local old: { [string]: any } = {}
for id in KIND do
	local model = named(id)
	local building = shared.readBuilding(model)
	local point = model:GetAttribute("DoorPoint")
	local side = if point then 1 else building.side
	old[id] = {
		model = model,
		name = model.Name,
		rect = building.rect,
		out = model.Foundation.CFrame.ZVector * side,
		front = if point then model:GetPivot() * point else model.DoorBeam.CFrame.Position,
	}
end
local applied = swap.apply(NAME)
check("apply", applied.ok, applied.error)
check(
	"every module is loaded once and no library stays",
	loads == 11 and storage:FindFirstChild("VR_CrownLib") == nil,
	loads
)
check("the lock is released", storage:FindFirstChild("VR_VillagesLock") == nil)
check("the record is done", storage.VR_CrownSwap[NAME]:GetAttribute("State") == "done")
local instances, first = 0, snapshot()
for id, kind in KIND do
	local model, was, bad = named(id), old[id], nil
	local spec = data.houses[kind]
	instances += 1 + #model:GetDescendants()
	local frame = model:GetPivot()
	local function near(at: any, list: { number }): boolean
		return (frame:PointToObjectSpace(at) - Vector3.new(list[1], list[2], list[3])).Magnitude < 0.05
	end
	if
		model:GetAttribute("CrownSwap") ~= was.name
		or model:GetAttribute("Role") ~= was.model:GetAttribute("Role")
	then
		bad = "names"
	elseif not was.model:IsDescendantOf(storage) then
		bad = "the old house is not stored"
	elseif frame.ZVector:Dot(was.out) < 0.999 then
		bad = "looks another way"
	elseif math.abs(frame.Position.Y - 8) > 0.01 then
		bad = "not on the ground"
	end
	for _, x in { -0.5, 0.5 } do
		for _, z in { -0.5, 0.5 } do
			local p = frame * Vector3.new(x * spec.footprint[1], 0, z * spec.footprint[2])
			if shared.rectDistance(was.rect, p.X, p.Z) > 0.06 then
				bad = "leaves the old footprint"
			end
		end
	end
	local rect = shared.readBuilding(model).rect
	if math.abs(rect.w - spec.footprint[1]) > 0.01 or math.abs(rect.d - spec.footprint[2]) > 0.01 then
		bad = "size read by vr_villages"
	end
	-- Attributes for HouseContainers and HouseLayout.
	local size, spot = model:GetAttribute("Footprint"), model:GetAttribute("ChestSpot")
	if size.X ~= rect.w and math.abs(size.X - rect.w) > 0.01 then
		bad = "Footprint"
	elseif
		spec.closed
		and (model:GetAttribute("House") ~= "crown-" .. kind or math.abs(spot.X - spec.chestSpot[1]) > 0.01)
	then
		bad = "no House record"
	elseif not spec.closed and (model:GetAttribute("House") ~= nil or spot ~= nil) then
		bad = "the open smithy has a House record"
	end
	-- Collision: the boxes of the data, invisible; meshes never collide.
	local boxes = model.Collision:GetChildren()
	if #boxes ~= #spec.boxes then
		bad = "boxes"
	end
	for index, box in boxes do
		if
			box.Name ~= spec.boxes[index].name
			or not near(box.CFrame.Position, spec.boxes[index].position)
			or box.Transparency ~= 1
			or not box.CanCollide
		then
			bad = "box " .. box.Name
		end
	end
	for _, mesh in model:GetDescendants() do
		if mesh:IsA("BasePart") and not mesh.Anchored then
			bad = "loose part"
		elseif
			mesh:IsA("MeshPart")
			and (mesh.CanCollide or mesh.CanQuery or mesh.Color ~= roblox.Color3.new(1, 1, 1))
		then
			bad = "mesh " .. mesh.Name
		end
	end
	-- The door as EldoriaDoors reads it; the leaf only sits here when the module was turned.
	local door = model.Openables:FindFirstChild("door-1")
	local leaf, record = door.Leaf1, spec.openables[1]
	local hinge = leaf.CFrame * leaf.Hinge.CFrame
	if
		not door:HasTag("EldoriaOpenable")
		or door:GetAttribute("Open") ~= false
		or door:GetAttribute("OpenAngle") ~= 100
		or leaf:GetAttribute("HingeSign") ~= -1
	then
		bad = "door"
	elseif
		not near(door.Collider.CFrame.Position, record.collider.position)
		or not near(hinge.Position, record.leaves[1].position)
	then
		bad = "collider or hinge"
	elseif not near(leaf.CFrame.Position, { record.collider.position[1] - 0.01, 6.6, 8.357 }) then
		bad = "leaf at " .. tostring(frame:PointToObjectSpace(leaf.CFrame.Position))
	end
	local opened = hinge * CFrame.Angles(0, math.rad(-100), 0) * hinge:Inverse() * leaf.CFrame
	if frame:PointToObjectSpace(opened.Position).Z < spec.footprint[2] / 2 then
		bad = "the door opens inwards"
	end
	check(id .. " is a proper " .. kind, bad == nil, bad)
end
check("instances as estimated", instances == applied.newInstances, instances .. "/" .. applied.newInstances)
local b02 = named("b02")
local doorAt = b02:GetPivot() * b02:GetAttribute("DoorPoint")
check(
	"the door is as near to the old one as possible",
	math.abs((doorAt - old.b02.front).Z) < 2.1,
	(doorAt - old.b02.front).Z
)
check("the smithy keeps its guard", named("b07"):GetAttribute("GuardSite") == "forge")
check("the clone was replaced in its own folder", named("s01").Parent.Parent.Name == "Kirchdorf")
check(
	"barrel and smoke of b06 are stored, the rest stays",
	applied.thingsStored == 2 and #village.Props:GetChildren() == 3 and #village.Fx:GetChildren() == 1
)
local at = named("b01"):GetPivot().Position
check(
	"no blades in a room",
	voxelAt(math.floor(at.X / 4), 1, math.floor(at.Z / 4)) == Enum.Material.LeafyGrass
)

local again = swap.apply(NAME)
check(
	"a second apply does nothing",
	again.ok and again.already and difference(first, snapshot()) == nil and loads == 11,
	again.error
)
check("report waits for restore", says(swap.report(NAME), "restore("))

-- ---------------------------------------------------------------------------------------------- refusals of the other tools

check(
	"vr_villages refuses to plan and build",
	says(villages.plan(NAME), "vr_crownswap") and says(villages.build(NAME), "vr_crownswap")
)
check(
	"the shared restore refuses",
	says(shared.restore(NAME), "vr_crownswap")
		and says(shared.restore(NAME, { store = "VR_WoodSwap" }), "vr_crownswap")
)
check(
	"vr_woodswap refuses all three",
	says(woodswap.plan(NAME), "vr_crownswap")
		and says(woodswap.build(NAME), "vr_crownswap")
		and says(woodswap.clear(NAME), "vr_crownswap")
)
local fake = folder("village_aehrenfeld", storage.VR_CrownSwap)
check("vr_villages refuses to clear", says(villages.clear("village_aehrenfeld"), "vr_crownswap"))
fake.Parent = nil
check("the refusals changed nothing", difference(first, snapshot()) == nil)
measured = {}
check("size counts the record", villages.size().ok and measured.VR_CrownSwap == true)

-- ---------------------------------------------------------------------------------------------- restore

local function untouched(label: string)
	check(
		label,
		difference(before, snapshot()) == nil and storageNames() == storageBefore,
		difference(before, snapshot()) or storageNames()
	)
end
local restored = swap.restore(NAME)
check("restore", restored.ok and restored.lost == 0 and restored.removed == instances, restored.error)
untouched("restore puts everything back exactly")
check(
	"the old houses are the same instances",
	old.b01.model.Parent == village.Buildings and old.s01.model:IsDescendantOf(village)
)
check("a second restore is harmless", swap.restore(NAME).ok)
untouched("and changes nothing")

-- ---------------------------------------------------------------------------------------------- failures

terrainMB, newMB = 98.99, 0
check("the estimate stops it", says(swap.apply(NAME), "hard stop is 99 MB") and loads == 11)
terrainMB, newMB = 97, 3
check("the measured size stops it", says(swap.apply(NAME), "refused: the map would measure 100"))
untouched("a refused size leaves nothing")
terrainMB, newMB, builtMB = 97, 1, 3
local late = swap.apply(NAME)
check(
	"the size afterwards rolls back",
	says(late, "rolled back: ") and says(late, "100.0 MB") and not says(late, "NOT"),
	late.error
)
untouched("that rollback is exact")
terrainMB, newMB, builtMB = 50, 1, 1
for _, name in { "Terrain", "CrownSwap" } do
	serializeFails = name
	check("unmeasurable " .. name, says(swap.apply(NAME), "cannot be measured"))
	untouched("nothing is left without " .. name)
end
serializeFails = "VR_CrownSwap"
check("unmeasurable afterwards", says(swap.apply(NAME), "rolled back: the size cannot be measured"))
untouched("that is rolled back too")
serializeFails = ""

brokenAsset = "env-crownhouse-roof-bay"
check("a module that does not load", says(swap.apply(NAME), "cannot load env-crownhouse-roof-bay"))
brokenAsset, unturned = "", true
check("a module that looks the wrong way", says(swap.apply(NAME), "is not where the kit has it"))
unturned = false
untouched("nothing is left without modules")

swapsLeft = 3
local stopped = swap.apply(NAME)
check("a stop in the middle is reported", stopped.ok == false, stopped.error)
check(
	"apply and report see the half swap",
	says(swap.apply(NAME), "restore(") and says(swap.report(NAME), "restore(")
)
swapsLeft = math.huge
check("restore after the stop", swap.restore(NAME).ok)
untouched("nothing is left of the stop")
onReplace = function()
	village.Markers.yard_loot:RemoveTag("LootContainer")
end
local differs = swap.apply(NAME)
onReplace = nil
village.Markers.yard_loot:AddTag("LootContainer")
check(
	"a lost loot container rolls back",
	says(differs, "rolled back: the marker yard_loot") and not says(differs, "NOT"),
	differs.error
)
untouched("exactly")

-- A library that is there already is used and left alone.
local lib = folder("VR_CrownLib", storage)
for asset in swap.assets do
	upload(asset).Parent = lib
end
loads, measured = 0, {}
check(
	"apply with a library",
	swap.apply(NAME).ok and loads == 0 and measured.VR_CrownLib == true and lib.Parent == storage
)
check("restore with a library", swap.restore(NAME).ok and #lib:GetChildren() == 11)
lib.Parent = nil
untouched("exact again")
finish()
