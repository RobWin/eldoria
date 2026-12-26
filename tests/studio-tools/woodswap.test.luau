-- Run: lune run tests/studio-tools/woodswap.test.luau
-- Dry run of tools/studio/vr_woodswap.luau with the real vr_villages and vr_woodhouses on a made-up Muehlfurt (houses
-- reduced to foundation, door and wall). Not covered: the real village, real meshes, looks, real sizes in MB.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("woodswap")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum
local NAME = "village_muehlfurt"
local CX, CZ = -1500, 2500

local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local storage = place:GetService("ServerStorage")
Instance.new("Terrain").Parent = workspace

-- ---------------------------------------------------------------------------------------------- engine stand-ins

local voxels: { [string]: any } = {}
-- A paved lane runs close behind b05 (see HOUSES), the rest is grass.
local function baseMaterial(ix: number, iz: number): any
	local x, z = ix * 4 + 2, iz * 4 + 2
	return if x > CX - 72
			and x < CX - 28
			and z > CZ - 14
			and z < CZ - 9.9
		then Enum.Material.Cobblestone
		else Enum.Material.Grass
end
local function voxelAt(ix: number, iy: number, iz: number): any
	local set = voxels[ix .. "," .. iy .. "," .. iz]
	return set or (if iy < 2 then baseMaterial(ix, iz) else Enum.Material.Air)
end

-- Vertical rays meet terrain at y = 8 with a steep bank under b06, others the parts of the filter.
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
-- Sizes in MB: the terrain, the new houses; the stand-in can also fail like the engine does.
local terrainMB, newMB, serializeFails = 50, 1, false
roblox.implementMethod("SerializationService", "SerializeInstancesAsync", function(_, list)
	assert(not serializeFails, "cannot serialize")
	local size = if list[1]:IsA("Terrain") then terrainMB elseif list[1].Name == "WoodSwap" then newMB else 0
	return buffer.create(math.floor(size * 1000000))
end)
local running = false
roblox.implementMethod("RunService", "IsRunning", function()
	return running
end)
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)
-- Pivot of a model = its first part; good enough, because the tool only moves pivots rigidly.
local function firstPart(model: any): any
	return model:FindFirstChildWhichIsA("BasePart", true)
end
roblox.implementMethod("PVInstance", "GetPivot", function(self)
	return if self:IsA("Model") then firstPart(self).CFrame else self.CFrame
end)
roblox.implementMethod("PVInstance", "PivotTo", function(self, target)
	local shift = target * firstPart(self).CFrame:Inverse()
	for _, part in self:GetDescendants() do
		if part:IsA("BasePart") then
			part.CFrame = shift * part.CFrame
		end
	end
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
local swap = load("tools/studio/vr_woodswap.luau")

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

local DOOR = 12 -- of the walkable house
local function house(
	parent: any,
	id: string,
	kit: string,
	x: number,
	z: number,
	yaw: number,
	w: number,
	d: number,
	role: string
): any
	local model = Instance.new("Model")
	model.Name = id .. "_" .. kit
	model:SetAttribute("Role", role)
	model.Parent = parent
	local frame = CFrame.new(x, 8.4, z) * CFrame.Angles(0, math.rad(yaw), 0)
	if kit == "env-greenvale-house-walkable" then
		part("Foundation", Vector3.new(w - 2, 2, d - 2), frame * CFrame.new(0, -2.95, 0), model)
		local collision = Instance.new("Model")
		collision.Name = "Collision"
		collision.Parent = model
		local left, right = DOOR - 3, w / 2 - DOOR - 3
		part(
			"Wall",
			Vector3.new(w / 2 + left, 12, 1),
			frame * CFrame.new((left - w / 2) / 2, 6, d / 2 - 2),
			collision
		)
		part(
			"Wall",
			Vector3.new(right, 12, 1),
			frame * CFrame.new(DOOR + 3 + right / 2, 6, d / 2 - 2),
			collision
		)
		part("Wall", Vector3.new(w, 12, 1), frame * CFrame.new(0, 6, 2 - d / 2), collision)
	else
		part("Foundation", Vector3.new(w - 2.2, 2, d - 2.2), frame * CFrame.new(0, -1.35, 0), model)
		part("DoorBeam", Vector3.new(7, 0.8, 2), frame * CFrame.new(0, 8.3, d / 2 - 2), model)
	end
	part("Wall", Vector3.new(w - 4, 10, 1), frame * CFrame.new(0, 5, 2 - d / 2), model)
	return model
end

-- id, kit, x, z (from the centre), yaw, w, d, role. Doors look to local +Z.
local HOUSES = {
	"b01|env-greenvale-house-walkable|-150|-100|0|50|38|inn",
	"b02|env-greenvale-house-walkable|-50|-100|90|50|38|house",
	"b03|env-hum-village-farmhouse|50|-100|30|45.5|32|farm",
	"b04|env-hum-long-house|150|-100|0|41.5|19|house",
	"b05|env-hum-stone-cottage|-50|0|0|22.3|19|house", -- paving right behind it
	"b06|env-hum-village-cottage|0|0|0|29.5|24|house", -- on a steep bank
	"b07|env-hum-stone-cottage|100|0|180|28|28|house",
	"b08|env-hum-stone-cottage|150|0|200|28|28|house",
	"b09|env-hum-village-cottage|-150|100|10|29.5|26|house",
	"b10|env-hum-village-storehouse|-50|100|75|35.6|31|store",
	"b11|env-hum-log-house|50|100|0|29.5|26|house",
	"b12|env-hum-village-farmhouse|150|100|0|45.5|32|farm",
	"b13|env-greenvale-willowmill|-150|0|0|40|40|mill",
	"b14|placeholder-hum-smithy|0|170|0|28|24|forge",
	"b15|env-hum-village-farmhouse|-100|170|0|45.5|32|farm",
	"b16|env-hum-village-farmhouse|100|170|0|45.5|32|farm",
	"b17|env-hum-stone-cottage|-26.7|170|0|22.3|19|house", -- squeezed in: a neighbour on its right
	"b18|env-hum-village-farmhouse|170|170|0|45.5|32|farm",
}

local root, village
local function buildPlace()
	for _, name in { "VierReiche", "VierReiche_Natur" } do
		local old = workspace:FindFirstChild(name)
		if old then
			old.Parent = nil
		end
	end
	voxels = {}
	root = folder("VierReiche", workspace)
	village = Instance.new("Model")
	village.Name = NAME
	village.Parent = root
	local buildings, props = folder("Buildings", village), folder("Props", village)
	local markers, fx = folder("Markers", village), folder("Fx", village)
	for _, row in HOUSES do
		local f = string.split(row, "|")
		local n = {}
		for i = 3, 7 do
			n[i] = tonumber(f[i]) :: number
		end
		house(buildings, f[1], f[2], CX + n[3], CZ + n[4], n[5], n[6], n[7], f[8]):AddTag("EldoriaFx")
	end
	local function prop(name: string, x: number, z: number)
		local model = Instance.new("Model")
		model.Name = name
		model.Parent = props
		part("Body", Vector3.new(3, 3, 3), CFrame.new(CX + x, 9.5, CZ + z), model)
	end
	prop("p001_env-mod-hum-barrel", 150, 98) -- inside b12
	prop("p002_env-hum-village-well", 0, 60)
	prop("p003_env-mod-hum-torch-pole", 20, -60)
	part("Rauch", Vector3.one, CFrame.new(CX + 152, 30, CZ + 104), fx) -- above b12
	part("Fackel", Vector3.one, CFrame.new(CX + 20, 14, CZ - 60), fx)
	local function marker(name: string, tag: string, x: number, z: number, guard: string)
		local out = part(name, Vector3.new(4, 1, 4), CFrame.new(CX + x, 9.4, CZ + z), markers)
		out:AddTag(tag)
		out:SetAttribute("GuardSite", guard)
	end
	marker("hof_loot1", "LootContainer", 150, 100, "hof")
	marker("hof_loot2", "LootContainer", 145, 100, "hof")
	marker("hof_camp", "EnemyCamp", 150, 130, "hof")
	marker("inn_loot", "LootContainer", -150, -100, "inn")
	marker("yard_loot", "LootContainer", 0, 80, "yard")
	local wood = folder("Sektor", folder("VierReiche_Natur", workspace))
	for i = -10, 10 do
		for k = -10, 10 do
			part("Pflanze", Vector3.new(2, 6, 2), CFrame.new(CX + i * 20, 10, CZ + k * 20), wood)
		end
	end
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
local function idOf(name: string): string
	return string.sub(name, 1, 3)
end

-- ---------------------------------------------------------------------------------------------- mounting

buildPlace()
check("plan names the missing module", says(swap.plan(NAME), "vr_villages.luau"))
local toolFolder = folder("_VR_Tools", storage)
for name, file in
	{
		Villages = "vr_villages",
		WoodHouses = "vr_woodhouses",
		KitManifestWood = "vr_kit_manifest_wood",
		WoodHouseData = "vr_woodhouse_data",
	}
do
	local module = Instance.new("ModuleScript")
	module.Name = name
	module.Parent = toolFolder
	mountFile(name, file)
end
check("plan needs the bundle", says(swap.plan(NAME), "KitWoodhouse1"))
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
end
check("unknown settlement", says(swap.plan("castle_lumenhold"), "unknown"))
check("missing settlement", says(swap.plan("village_koenigsbruecke"), "is missing"))
running = true
check("nothing in a playtest", says(swap.build(NAME), "playtest") and says(swap.clear(NAME), "playtest"))
running = false

-- ---------------------------------------------------------------------------------------------- plan

local before, storageBefore = snapshot(), storageNames()
local plan = swap.plan(NAME)
check("plan", plan.ok, plan.error)
check("plan writes nothing", difference(before, snapshot()) == nil and storageNames() == storageBefore)
local why: { [string]: string } = {}
for _, list in { plan.misfits, plan.stone, plan.kept } do
	for _, row in list do
		why[idOf(row.model)] = row.why
	end
end
check("the inn stays", why.b01 == "landmark: inn", why.b01)
check("paving blocks a deeper house", why.b05 == "on paving", why.b05)
check(
	"a steep bank keeps the old house",
	string.find(why.b06 or "", "ground differs", 1, true) ~= nil,
	why.b06
)
check("a close neighbour keeps the old house", string.find(why.b17 or "", "b14", 1, true) ~= nil, why.b17)
check("three misfits are enough stone", #plan.misfits == 3 and #plan.stone == 0, #plan.misfits)
check("15 houses, 12 swapped", plan.houses == 15 and plan.swapped == 12, plan.houses .. "/" .. plan.swapped)
local keepLogs = swap.plan(NAME, { keep = { ["env-hum-log-house"] = true } })
check("opts.keep", keepLogs.ok and keepLogs.houses == 14, keepLogs.houses)

-- ---------------------------------------------------------------------------------------------- build

local marks: { [string]: any } = {}
for _, inst in village.Markers:GetChildren() do
	marks[inst.Name] = inst.CFrame
end
local old: { [string]: any } = {}
for _, model in village.Buildings:GetChildren() do
	old[idOf(model.Name)] =
		{ frame = model.Foundation.CFrame, size = model.Foundation.Size, name = model.Name }
end
local built = swap.build(NAME)
check("build", built.ok, built.error)
check("the library is not left behind", storage:FindFirstChild("VR_WoodLib") == nil)
check("the lock is released", storage:FindFirstChild("VR_VillagesLock") == nil)
check("the record is done", storage.VR_WoodSwap[NAME]:GetAttribute("State") == "done")
check("second build and plan are refused", says(swap.build(NAME), "clear") and says(swap.plan(NAME), "clear"))
check("as many buildings as before", #village.Buildings:GetChildren() == #HOUSES)

local bad, count, instances = nil, 0, 0
local rects = {}
for _, model in village.Buildings:GetChildren() do
	local id, foundation = idOf(model.Name), model.Foundation
	table.insert(rects, { id = id, frame = foundation.CFrame, size = foundation.Size })
	local from = model:GetAttribute("WoodSwap")
	if from then
		count += 1
		instances += 1 + #model:GetDescendants()
		local was = old[id]
		if from ~= was.name or type(model:GetAttribute("House")) ~= "string" then
			bad = id .. " has the wrong attributes"
		end
		-- Front on the old front, looking the same way, on the ground.
		local a, b = foundation.CFrame, was.frame
		if a.ZVector:Dot(b.ZVector) < 0.999 then
			bad = id .. " looks another way"
		end
		local offset = b:PointToObjectSpace(a.Position)
		local front = offset.Z + foundation.Size.Z / 2 - was.size.Z / 2
		if math.abs(front) > 0.3 and (math.abs(offset.X) > 0.3 or math.abs(offset.Z) > 0.3) then
			bad = string.format("%s: front %.2f off", id, front)
		end
		if math.abs(a.Position.Y + foundation.Size.Y / 2 - 8) > 0.01 then
			bad = id .. " is not on the ground"
		end
	elseif why[id] == nil and id ~= "b13" and id ~= "b14" then
		bad = id .. " was not swapped"
	end
end
check("houses stand on the old spot", bad == nil, bad)
check("swapped as reported", count == built.swapped and count == #built.buildings, count)
check("instances as estimated", instances == built.newInstances, instances .. "/" .. built.newInstances)
for i, a in rects do
	for k, b in rects do
		if i ~= k then
			for x = -0.5, 0.5, 0.1 do
				for z = -0.5, 0.5, 0.1 do
					local p = b.frame:Inverse() * (a.frame * Vector3.new(x * a.size.X, 0, z * a.size.Z))
					if math.abs(p.X) < b.size.X / 2 and math.abs(p.Z) < b.size.Z / 2 then
						bad = a.id .. " in " .. b.id
					end
				end
			end
		end
	end
end
check("no house inside another", bad == nil, bad)
for _, row in built.buildings do
	if row.model == old.b02.name then
		check("the door of the walkable house was found by rays", row.doorFrom == "rays", row.doorFrom)
		check("its new door is on the old door", row.doorOnDoor)
	end
end
check("openables keep their tag", #tags:GetTagged("EldoriaOpenable") > built.swapped)

-- Loot moves inside its house, everything else stays.
local host = nil
for _, model in village.Buildings:GetChildren() do
	host = if idOf(model.Name) == "b12" then model else host
end
check("all markers are there", #village.Markers:GetChildren() == 5)
for name, frame in marks do
	local inst = village.Markers:FindFirstChild(name)
	if string.sub(name, 1, 8) == "hof_loot" then
		local p = host.Foundation.CFrame:PointToObjectSpace(inst.CFrame.Position)
		local spot = host:GetAttribute("ChestSpot")
		check(
			name .. " is on the floor of the new house",
			math.abs(p.X) < host.Foundation.Size.X / 2
				and math.abs(p.Z) < host.Foundation.Size.Z / 2
				and math.abs(inst.CFrame.Position.Y - 8 - spot.Y - 1) < 0.05
		)
		check(
			name .. " keeps tag, site and turn",
			inst:HasTag("LootContainer")
				and inst:GetAttribute("GuardSite") == "hof"
				and inst.CFrame.XVector == frame.XVector
		)
	else
		check(name .. " did not move", inst.CFrame == frame)
	end
end
local apart = village.Markers.hof_loot1.CFrame.Position - village.Markers.hof_loot2.CFrame.Position
check("two chests do not share a spot", apart.Magnitude > 5, apart.Magnitude)
check("the barrel inside went, the well stays", #village.Props:GetChildren() == 2 and built.thingsStored == 2)
check(
	"the smoke went, the torch stays",
	#village.Fx:GetChildren() == 1 and village.Fx:FindFirstChild("Fackel") ~= nil
)
local inRoom, blades = nil, nil
for _, rect in rects do
	if why[rect.id] == nil and rect.id ~= "b13" and rect.id ~= "b14" then
		for _, plant in workspace.VierReiche_Natur.Sektor:GetChildren() do
			local p = rect.frame:PointToObjectSpace(plant.CFrame.Position)
			if math.abs(p.X) < rect.size.X / 2 and math.abs(p.Z) < rect.size.Z / 2 then
				inRoom = rect.id
			end
		end
		local p = rect.frame.Position
		if voxelAt(math.floor(p.X / 4), 1, math.floor(p.Z / 4)) == Enum.Material.Grass then
			blades = rect.id
		end
	end
end
check("no plant in a room", inRoom == nil and built.plantsStored > 0, inRoom)
check("no grass blades in a room", blades == nil, blades)
local painted = nil
for key, material in voxels do
	local n = string.split(key, ",")
	if
		baseMaterial(tonumber(n[1]) :: number, tonumber(n[3]) :: number) ~= Enum.Material.Grass
		or material ~= Enum.Material.LeafyGrass
	then
		painted = key
	end
end
check("only grass was changed", painted == nil, painted)

-- ---------------------------------------------------------------------------------------------- clear and refusals

local record = folder(NAME, folder("VR_Villages", storage))
check("clear waits for vr_villages", says(swap.clear(NAME), "clear it there first"))
check(
	"the refused clear changed nothing",
	storage.VR_WoodSwap:FindFirstChild(NAME) ~= nil and count == built.swapped
)
record.Parent.Parent = nil
local cleared = swap.clear(NAME)
check("clear", cleared.ok and cleared.lost == 0 and cleared.removed == instances, cleared.error)
check(
	"clear restores everything exactly",
	difference(before, snapshot()) == nil,
	difference(before, snapshot())
)
check("clear leaves nothing in the storage", storageNames() == storageBefore, storageNames())
check("a second clear is harmless", swap.clear(NAME).ok and difference(before, snapshot()) == nil)

folder(NAME, folder("VR_Villages", storage))
check(
	"a village of vr_villages is refused",
	says(swap.plan(NAME), "VR_Villages") and says(swap.build(NAME), "VR_Villages")
)
storage.VR_Villages.Parent = nil
folder("VR_VillagesLock", storage)
check(
	"the lock of vr_villages counts",
	says(swap.build(NAME), "VR_VillagesLock") and says(swap.clear(NAME), "VR_VillagesLock")
)
storage.VR_VillagesLock.Parent = nil

-- A stop in the middle: rolled back, or put back later from the record.
swapsLeft = 3
check("a failing build reports it", swap.build(NAME).ok == false)
swapsLeft = math.huge
check("clear after the failed build", swap.clear(NAME).ok)
check(
	"nothing is left of it",
	difference(before, snapshot()) == nil and storageNames() == storageBefore,
	difference(before, snapshot())
)

-- With enough room everywhere two of 15 houses stay on purpose: stone cottages.
for _, id in { "b05", "b06", "b17" } do
	for _, model in village.Buildings:GetChildren() do
		if idOf(model.Name) == id then
			model.Parent = nil
		end
	end
end
local roomy = swap.plan(NAME)
check(
	"about one in eight stays stone",
	roomy.houses == 12 and #roomy.stone == 2 and roomy.swapped == 10,
	#roomy.stone
)
for _, row in roomy.stone do
	check("a stone cottage stays " .. row.model, row.kit == "env-hum-stone-cottage", row.kit)
end
buildPlace()

-- A start that is just far enough from the old markers and too close to the moved loot: the house with the loot stays.
local function sitePoints(): { any }
	local out = {}
	for _, inst in village.Markers:GetChildren() do
		if inst:GetAttribute("GuardSite") == "hof" then
			table.insert(out, inst.CFrame.Position)
		end
	end
	return out
end
local function nearest(points: { any }, at: any): number
	local best = math.huge
	for _, p in points do
		best = math.min(best, math.sqrt((p.X - at.X) ^ 2 + (p.Z - at.Z) ^ 2))
	end
	return best
end
local oldPoints = sitePoints()
check("build for the start rule", swap.build(NAME).ok)
local newPoints = sitePoints()
swap.clear(NAME)
local spot = nil
for angle = 0, 359 do
	for reach = 190, 260 do
		local a = math.rad(angle)
		local at = Vector3.new(CX + 150 + math.cos(a) * reach, 9, CZ + 100 + math.sin(a) * reach)
		if spot == nil and nearest(oldPoints, at) > 220.2 and nearest(newPoints, at) < 219.8 then
			spot = at
		end
	end
end
check("there is such a start", spot ~= nil)
local start = part("RunStart", Vector3.one, CFrame.new(spot), root)
start:AddTag("RunStart")
local guardedPlan = swap.plan(NAME)
local stayed = false
for _, row in guardedPlan.misfits do
	stayed = stayed or idOf(row.model) == "b12"
end
check("the house with the loot stays", guardedPlan.ok and stayed, guardedPlan.error)
check("no rule gets worse", guardedPlan.rulesAfter.startsTooClose <= guardedPlan.rulesBefore.startsTooClose)
start.Parent = nil

-- The size limit: first the estimate, then the measured size of the new houses.
terrainMB, newMB = 98.99, 0
before = snapshot()
check("size", swap.size().ok and math.abs(swap.size().total - 98.99) < 0.01)
check("the estimate stops the build", says(swap.build(NAME), "hard stop is 99 MB"))
terrainMB, newMB = 97, 3
check("the measured size stops the build", says(swap.build(NAME), "the map would measure 100"))
check(
	"the refusals leave nothing",
	difference(before, snapshot()) == nil and storageNames() == storageBefore,
	storageNames()
)

-- A build refuses when the size cannot be measured.
terrainMB, newMB = 50, 1
serializeFails = true
check("an unmeasurable size stops the build", says(swap.build(NAME), "cannot be measured"))
serializeFails = false
check(
	"the unmeasured refusal leaves nothing",
	difference(before, snapshot()) == nil and storageNames() == storageBefore,
	difference(before, snapshot())
)

-- A prop that is a loot container inside a swapped house moves with the loot and is never stored away.
local barrel = village.Props:FindFirstChild("p001_env-mod-hum-barrel")
barrel:AddTag("LootContainer")
before = snapshot()
local barrelAt = barrel.Body.CFrame.Position
local withBarrel = swap.build(NAME)
check("build with a loot prop", withBarrel.ok, withBarrel.error)
check(
	"the loot prop stays in the world, tagged",
	barrel:IsDescendantOf(workspace) and barrel.Parent == village.Props and barrel:HasTag("LootContainer")
)
check(
	"the loot prop moved with its house",
	(barrel.Body.CFrame.Position - barrelAt).Magnitude > 0.01 or withBarrel.lootMoved >= 3,
	withBarrel.lootMoved
)
check("the loot prop counts as moved loot", withBarrel.lootMoved == 3, withBarrel.lootMoved)
check("the clear of a loot prop is exact", swap.clear(NAME).ok and difference(before, snapshot()) == nil)

-- Containers that differ after the swap roll the build back.
before = snapshot()
onReplace = function()
	village.Markers.yard_loot:RemoveTag("LootContainer")
end
local differs = swap.build(NAME)
onReplace = nil
village.Markers.yard_loot:AddTag("LootContainer")
check("a lost container rolls back", says(differs, "loot containers differ") and says(differs, "rolled back"))
check("not NOT rolled back", string.find(differs.error, "NOT rolled back", 1, true) == nil, differs.error)
check(
	"the rollback restored everything",
	difference(before, snapshot()) == nil and storageNames() == storageBefore,
	difference(before, snapshot())
)

-- A restore that fails during the rollback is reported, not thrown.
local calls = 0
onReplace = function()
	calls += 1
	if calls > 2 then
		error("terrain is gone")
	end
end
local stuck = swap.build(NAME)
onReplace = nil
check("a failed rollback says so", says(stuck, "NOT rolled back"), stuck.error)
check("the failed rollback keeps the record", storage.VR_WoodSwap:FindFirstChild(NAME) ~= nil)
check("clear puts it right afterwards", swap.clear(NAME).ok)
check(
	"nothing is left of the stuck build",
	difference(before, snapshot()) == nil and storageNames() == storageBefore,
	difference(before, snapshot())
)
finish()
