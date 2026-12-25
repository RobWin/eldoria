-- Run: lune run tests/studio-tools/villages.test.luau
-- Dry run of tools/studio/vr_villages.luau with the generated plan on a small copy of Aehrenfeld (positions of the real
-- place builder data, houses reduced to foundation, door and wall). Not covered: real meshes, terrain shape, looks, size.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("villages")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum
local NAME = "village_aehrenfeld"
local CX, CZ = 595, 4629

local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local storage = place:GetService("ServerStorage")
Instance.new("Terrain").Parent = workspace

-- ---------------------------------------------------------------------------------------------- engine stand-ins

local wet = nil :: any -- { x, z, r }: a lake for the 90 % rule
local voxels: { [string]: any } = {}
local function baseMaterial(ix: number, iz: number): any
	local x, z = ix * 4 + 2, iz * 4 + 2
	local t = math.clamp(((x - 545) * -45 + (z - 4408) * -158) / (45 ^ 2 + 158 ^ 2), 0, 1)
	if (x - 545 + 45 * t) ^ 2 + (z - 4408 + 158 * t) ^ 2 < 14 ^ 2 then
		return Enum.Material.Cobblestone -- the real road
	end
	return if (x - 600) ^ 2 + (z - 4600) ^ 2 < 200 ^ 2 then Enum.Material.Ground else Enum.Material.Grass
end
local function voxelAt(ix: number, iy: number, iz: number): any
	local set = voxels[ix .. "," .. iy .. "," .. iz]
	return set or (if iy < 2 then baseMaterial(ix, iz) else Enum.Material.Air)
end

-- Vertical rays meet flat terrain at y = 8 (or the lake), others the parts of the filter.
roblox.implementMethod("WorldRoot", "Raycast", function(_, from, way, params)
	if way.Y ~= 0 then
		local lake = wet and (from.X - wet.x) ^ 2 + (from.Z - wet.z) ^ 2 < wet.r ^ 2
		return {
			Position = Vector3.new(from.X, 8, from.Z),
			Material = if lake then Enum.Material.Water else Enum.Material.Grass,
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
roblox.implementMethod("Terrain", "ReplaceMaterial", function(_, region, resolution, from, to)
	assert(resolution == 4, "resolution must be 4")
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
local suspendWaits = false -- task.wait really suspends the running coroutine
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
				wait = function()
					if suspendWaits then
						coroutine.yield("waiting")
					end
				end,
			},
		},
		injectGlobals = true,
	})()
end

local data = load("tools/studio/vr_settlement_data.luau")
local villages = load("tools/studio/vr_villages.luau", function(source)
	return (string.gsub(source, 'game:GetService%("CollectionService"%)', "tags"))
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

local ORIGINALS = {
	"b01|env-greenvale-house-walkable|528.96|4577.26|72.15|50|38|inn",
	"b02|env-hum-village-storehouse|653.97|4649.4|229.65|35.6|31|store",
	"b03|env-hum-village-cottage|551.76|4647.57|139.65|29.5|24|house",
	"b04|env-hum-village-farmhouse|646.07|4545.86|319.65|45.5|32|farm",
	"b06|env-hum-log-house|486.36|4528.25|53.4|29.5|25|house",
	"b07|env-hum-stone-cottage|471.02|4573.59|83.4|22.3|21|house",
	"b09|env-hum-village-farmhouse|484.24|4674.22|128.4|45.5|32|farm",
	"b10|env-hum-long-house|527.63|4706.72|143.4|41.5|19|house",
	"b20|env-hum-long-house|595.2|4468.68|8.4|41.5|19|house",
	"b26|env-hum-long-house|615.6|4508.62|173.4|41.5|19|house",
	"b29|env-hum-long-house|665.2|4754.01|275.28|41.5|19|house",
}

local root, village
local function buildPlace(): ()
	for _, old in { "VierReiche", "VierReiche_Natur", "Ambiente_VierReiche" } do
		local found = workspace:FindFirstChild(old)
		if found then
			found.Parent = nil
		end
	end
	local store = storage:FindFirstChild("VR_Villages")
	if store then
		store.Parent = nil
	end
	voxels, wet, swapsLeft = {}, nil, math.huge
	root = folder("VierReiche", workspace)
	village = Instance.new("Model")
	village.Name = NAME
	village.Parent = root
	local buildings, props = folder("Buildings", village), folder("Props", village)
	local markers, fx = folder("Markers", village), folder("Fx", village)
	folder("Walls", village)
	for _, row in ORIGINALS do
		local f = string.split(row, "|")
		local n = {}
		for i = 3, 7 do
			n[i] = tonumber(f[i]) :: number
		end
		house(buildings, f[1], f[2], n[3], n[4], n[5], n[6], n[7], f[8])
	end
	local function prop(id: string, kit: string, x: number, z: number, w: number, d: number)
		local model = Instance.new("Model")
		model.Name = id .. "_" .. kit
		model.Parent = props
		part("Body", Vector3.new(w, 3, d), CFrame.new(x, 9.5, z) * CFrame.Angles(0, 0.4, 0), model)
	end
	prop("p001", "env-hum-village-well", 600, 4600, 8.6, 7)
	prop("p002", "env-mod-hum-barrel", 505, 4562, 3.5, 3.5)
	prop("p003", "env-mod-hum-stall-base", 618, 4610, 16, 12)
	prop("p004", "env-hum-village-woodpile", 557, 4548, 8.8, 4.2)
	prop("p005", "env-mod-hum-torch-pole", 595, 4560, 1.8, 1.6)
	part("FireAnchor_S", Vector3.one, CFrame.new(595, 14, 4560), fx):AddTag("EldoriaFx")
	local function marker(name: string, tag: string, x: number, z: number, y: number, guard: string)
		local out = part(name, Vector3.new(4, 1, 4), CFrame.new(x, y, z), markers)
		out:AddTag(tag)
		out:SetAttribute("GuardSite", NAME .. "_" .. guard)
	end
	marker(NAME .. "_speicher_camp1", "EnemyCamp", 631.49, 4630.31, 9, "speicher")
	marker(NAME .. "_fernhaus_camp1", "EnemyCamp", 640.14, 4738.25, 9, "fernhaus")
	marker(NAME .. "_hof_camp1", "EnemyCamp", 560.38, 4587.38, 9, "hof")
	marker(NAME .. "_speicher_loot1", "LootContainer", 653.97, 4649.41, 9.4, "speicher")
	marker(NAME .. "_fernhaus_loot3", "LootContainer", 665.19, 4754.01, 9.4, "fernhaus")
	marker(NAME .. "_hof_loot4", "LootContainer", 528.96, 4577.26, 9.4, "hof")

	-- Another human place: donors, one of them with a tag and a marker inside.
	local other = Instance.new("Model")
	other.Name = "village_muehlfurt"
	other.Parent = root
	local donors = folder("Buildings", other)
	house(donors, "b01", "env-greenvale-willowmill", -1423, 2398, 267, 82.2 * 0.74, 52.2 * 0.9, "mill")
	house(donors, "b02", "placeholder-hum-smithy", -1523, 2398, 10, 28, 24, "forge")
	house(donors, "b03", "env-hum-ruin-burnt-house", -1623, 2398, 10, 45, 79, "house")
	local spawn = part("SpawnPoint", Vector3.one, CFrame.new(-1523, 9, 2398), donors:GetChildren()[2])
	spawn:AddTag("LootContainer")
	donors:GetChildren()[2]:AddTag("EldoriaFx")

	-- Yard around the village with one fence and a field, a wood and an ambience plant.
	local around = Instance.new("Model")
	around.Name = "Umgebung_" .. NAME
	around.Parent = root
	local yard = folder("Yard", around)
	local fence = Instance.new("Model")
	fence.Name = "Fence"
	fence.Parent = yard
	for i = 0, 2 do
		part("Post", Vector3.new(0.5, 4.4, 0.5), CFrame.new(900 + i * 10, 9.4, 4900), fence)
		if i < 2 then
			part("Rail", Vector3.new(10, 0.4, 0.4), CFrame.new(905 + i * 10, 9.3, 4900), fence)
		end
	end
	local nature = folder("Sektor", folder("VierReiche_Natur", workspace))
	local ambience = folder("Aue", folder("Ambiente_VierReiche", workspace))
	for i = 0, 15 do
		for k = 0, 15 do
			local x, z = CX - 300 + i * 40, CZ - 300 + k * 40
			local host = if (i + k) % 2 == 0 then nature else ambience
			part("Pflanze", Vector3.new(2, 6, 2), CFrame.new(x, 10, z), host)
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
local opts = { data = data, wood = false } -- the wooden houses have their own section at the end

-- ---------------------------------------------------------------------------------------------- transform and doors

buildPlace()
check("unknown village", villages.plan("nirgendwo", opts).ok == false)
check("plan needs the data", villages.plan(NAME).ok == false)
running = true
check("no build in a playtest", villages.build(NAME, opts).ok == false and villages.clear(NAME).ok == false)
running = false

local before = snapshot()
local plan = villages.plan(NAME, opts)
check("plan", plan.ok, plan.error)
check("plan writes nothing", difference(before, snapshot()) == nil, difference(before, snapshot()))
check("all buildings or at least 90 %", plan.share >= 0.9, plan.placed .. " of " .. plan.planned)
check("59 planned buildings", plan.planned == 59)
check("every original with a fitting slot is used", plan.reused == #ORIGINALS, plan.reused)
check("turn is about 193 degrees", math.abs(plan.turn - 193.2) < 0.2, plan.turn)

-- The entry lies on the real road (545, 4408)-(500, 4250), 264 studs from the centre.
local ex, ez = plan.entry[1], plan.entry[2]
local side = (545 - 500) * (ez - 4250) - (4408 - 4250) * (ex - 500)
check("entry on the road", math.abs(side) / 164 < 0.01, side)
check("entry radius", math.abs(math.sqrt((ex - CX) ^ 2 + (ez - CZ) ^ 2) - 264) < 0.01)

-- Own transform from the plan data: x east, y north, then a turn; a mirrored plan would fail here.
local turn = math.rad(plan.turn)
local slots: { [string]: any } = {}
for _, row in data[NAME].buildings do
	local f = string.split(row, "|")
	local x, y = tonumber(f[10]) :: number, tonumber(f[11]) :: number
	local cx, cy = tonumber(f[7]) :: number, tonumber(f[8]) :: number
	local function world(px: number, py: number): (number, number)
		return CX + px * math.cos(turn) - py * math.sin(turn), CZ - px * math.sin(turn) - py * math.cos(turn)
	end
	local doorX, doorZ = world(x, y)
	local centreX, centreZ = world(cx, cy)
	slots[f[1]] = { kit = f[3], role = f[4], x = doorX, z = doorZ, cx = centreX, cz = centreZ }
end

local built = villages.build(NAME, opts)
check("build", built.ok, built.error)
check("second build is refused", villages.build(NAME, opts).ok == false)
check("plan after a build is refused", villages.plan(NAME, opts).ok == false)

local out = village:FindFirstChild("Kirchdorf")
local models: { [string]: any } = {}
for _, row in built.buildings do
	local parent = if row.original
		then village:FindFirstChild("Buildings")
		else out:FindFirstChild("Buildings")
	local name = if row.original then row.source else row.id .. "_" .. row.kit
	models[row.id] = parent:FindFirstChild(name)
end
local wrongDoor, wrongSide, onRoad, onLane = nil, nil, nil, nil
local rects = {}
for _, row in built.buildings do
	local model, slot = models[row.id], slots[row.id]
	if model == nil then
		wrongDoor = row.id .. " is missing"
		continue
	end
	local foundation = model:FindFirstChild("Foundation")
	local frame, size = foundation.CFrame, foundation.Size
	local beam = model:FindFirstChild("DoorBeam")
	local offset = if beam then 0 else DOOR
	local door = frame * Vector3.new(offset, 0, size.Z / 2 + 1.1)
	local miss = math.sqrt((door.X - slot.x) ^ 2 + (door.Z - slot.z) ^ 2)
	local allowed = if beam then 0.3 else 1 -- rays find a door to about half a stud
	if math.abs(miss - row.doorError) > allowed or (beam and row.doorError > 0.3) then
		wrongDoor = string.format("%s: %.2f, reported %.2f", row.id, miss, row.doorError)
	end
	-- The door looks away from the middle of the planned house.
	local out2 = frame.ZVector
	if out2.X * (slot.x - slot.cx) + out2.Z * (slot.z - slot.cz) <= 0 then
		wrongSide = row.id
	end
	table.insert(rects, { id = row.id, frame = frame, size = size, inverse = frame:Inverse() })
	for t = 0, 1, 0.01 do
		local p = frame:Inverse() * Vector3.new(545 - 45 * t, frame.Position.Y, 4408 - 158 * t)
		if math.abs(p.X) < size.X / 2 + 14 and math.abs(p.Z) < size.Z / 2 + 14 then
			local dx, dz = math.max(math.abs(p.X) - size.X / 2, 0), math.max(math.abs(p.Z) - size.Z / 2, 0)
			onRoad = if dx * dx + dz * dz < 14 ^ 2 then row.id else onRoad
		end
	end
end
check("doors are on the door points of the plan", wrongDoor == nil, wrongDoor)
check("doors look to the street", wrongSide == nil, wrongSide)
check("no building on the real road", onRoad == nil, onRoad)
for i, a in rects do
	for k, b in rects do
		if i < k then
			for x = -0.5, 0.5, 0.1 do
				for z = -0.5, 0.5, 0.1 do
					local p = b.inverse * (a.frame * Vector3.new(x * a.size.X, 0, z * a.size.Z))
					if math.abs(p.X) < b.size.X / 2 and math.abs(p.Z) < b.size.Z / 2 then
						onLane = a.id .. " in " .. b.id
					end
				end
			end
		end
	end
end
check("no building inside another", onLane == nil, onLane)

local roles: { [string]: any } = {}
for _, row in built.buildings do
	roles[slots[row.id].role] = row
end
check("the church is a farmhouse for now", roles.church and roles.church.kit == "env-hum-village-farmhouse")
check(
	"the inn is the original",
	roles.inn and roles.inn.original and roles.inn.source == "b01_env-greenvale-house-walkable"
)
check("the inn door was found by rays", roles.inn and roles.inn.doorFrom == "rays")
check("the willow mill is used", roles.mill and roles.mill.kit == "env-greenvale-willowmill")
check("the real smithy is used", roles.forge and roles.forge.kit == "placeholder-hum-smithy")
local reported = false
for _, row in built.standins do
	reported = reported or row.id == (roles.church and roles.church.id)
end
check("stand-ins are reported", reported)

-- ---------------------------------------------------------------------------------------------- clones and markers

local dirty = nil
for _, inst in out:GetDescendants() do
	if #inst:GetTags() > 0 or inst.Name == "SpawnPoint" or inst:GetAttribute("GuardSite") then
		dirty = inst:GetFullName()
	end
end
check("clones have no tags and no markers", dirty == nil, dirty)
check(
	"clones were made",
	#out:FindFirstChild("Buildings"):GetChildren() == built.cloned and built.cloned > 30
)
check(
	"the donor keeps its tag",
	root.village_muehlfurt.Buildings["b02_placeholder-hum-smithy"]:HasTag("EldoriaFx")
)
check("the churchyard has walls", #out:FindFirstChild("Walls"):GetChildren() > 6)

local markerFolder = village:FindFirstChild("Markers")
check("all markers are still there", #markerFolder:GetChildren() == 6)
local hosts = { speicher_loot1 = "b02", fernhaus_loot3 = "b29", hof_loot4 = "b01" }
for suffix, id in hosts do
	local marker = markerFolder:FindFirstChild(NAME .. "_" .. suffix)
	local inside = false
	for _, model in village:FindFirstChild("Buildings"):GetChildren() do
		if string.sub(model.Name, 1, 3) == id then
			local foundation = model:FindFirstChild("Foundation")
			local p = foundation.CFrame:PointToObjectSpace(marker.CFrame.Position)
			inside = math.abs(p.X) < foundation.Size.X / 2 and math.abs(p.Z) < foundation.Size.Z / 2
		end
	end
	check("loot stays in its house " .. id, inside and marker:HasTag("LootContainer"))
end
for _, marker in markerFolder:GetChildren() do
	if marker:HasTag("EnemyCamp") then
		local hit = nil
		for _, rect in rects do
			local p = rect.inverse * marker.CFrame.Position
			if math.abs(p.X) < rect.size.X / 2 + 5 and math.abs(p.Z) < rect.size.Z / 2 + 5 then
				hit = rect.id
			end
		end
		check("camp stands outside " .. marker.Name, hit == nil, hit)
	end
end
check("rules did not get worse", built.rulesAfter.sitesTooClose <= built.rulesBefore.sitesTooClose)

-- Terrain: old earth is gone, streets are paved, the real road is untouched, nothing but materials changed.
local function surface(x: number, z: number): any
	return voxelAt(math.floor(x / 4), 1, math.floor(z / 4))
end
local function atPlan(x: number, y: number): (number, number)
	return CX + x * math.cos(turn) - y * math.sin(turn), CZ - x * math.sin(turn) - y * math.cos(turn)
end
check("the plaza is paved", surface(atPlan(12, -92)) == Enum.Material.Cobblestone)
local bridge = nil
for _, row in data[NAME].lanes do
	local f = string.split(row, "|")
	if f[1] == "hauptstr_br2" then
		local n = string.split(f[4], ",")
		bridge = {
			(tonumber(n[1]) :: number + tonumber(n[3]) :: number) / 2,
			(tonumber(n[2]) :: number + tonumber(n[4]) :: number) / 2,
		}
	end
end
check(
	"the street goes on over the bridge",
	bridge and surface(atPlan(bridge[1], bridge[2])) == Enum.Material.Cobblestone
)
local churchRow = roles.church
check("no blades in the church", surface(churchRow.x, churchRow.z) == Enum.Material.LeafyGrass)
check("the old earth is grass", surface(atPlan(-30, 75)) ~= Enum.Material.Ground)
local roadTouched = nil
for t = 0, 1, 0.02 do
	local x, z = 545 - 45 * t, 4408 - 158 * t
	if surface(x, z) ~= baseMaterial(math.floor(x / 4), math.floor(z / 4)) then
		roadTouched = x .. "," .. z
	end
end
check("the real road is untouched", roadTouched == nil, roadTouched)
local blocked = nil
for _, name in { "VierReiche_Natur", "Ambiente_VierReiche" } do
	for _, inst in workspace:FindFirstChild(name):GetDescendants() do
		if inst:IsA("BasePart") then
			for _, rect in rects do
				local p = rect.inverse * inst.CFrame.Position
				if math.abs(p.X) < rect.size.X / 2 and math.abs(p.Z) < rect.size.Z / 2 then
					blocked = rect.id
				end
			end
		end
	end
end
check("no plant in a house", blocked == nil and built.plantsStored > 0, blocked)

-- ---------------------------------------------------------------------------------------------- clear

local cleared = villages.clear(NAME)
check("clear", cleared.ok and cleared.lost == 0, cleared.error)
check(
	"clear restores everything exactly",
	difference(before, snapshot()) == nil,
	difference(before, snapshot())
)
check("clear leaves no record", storage:FindFirstChild("VR_Villages") == nil)

-- An error inside the build is rolled back at once.
swapsLeft = 100
local limited = false
do
	local ok, result = pcall(villages.build, NAME, opts)
	limited = not ok or result.ok == false
end
swapsLeft = math.huge
check("a failing build reports it", limited)
villages.clear(NAME)
check("nothing is left of it", difference(before, snapshot()) == nil, difference(before, snapshot()))

-- build and clear both yield: a second call must not run inside the first.
do
	local function suspended(fn: any, ...: any): (any, any)
		local thread = coroutine.create(fn)
		local ok, state = coroutine.resume(thread, ...)
		return thread, if ok then state else "error: " .. tostring(state)
	end
	local function finishThread(thread: any)
		suspendWaits = false
		while coroutine.status(thread) == "suspended" do
			assert(coroutine.resume(thread))
		end
	end
	for _, second in { "build", "clear" } do
		suspendWaits = true
		local first, state = suspended(villages.build, NAME, opts)
		suspendWaits = false
		check(
			"first build is suspended when " .. second .. " runs",
			state == "waiting" and coroutine.status(first) == "suspended",
			state
		)
		local lock = storage:FindFirstChild("VR_VillagesLock")
		check("the lock is held and not archivable", lock ~= nil and lock.Archivable == false)
		local refused = villages[second](NAME, opts)
		check(
			second .. " during a build is refused",
			refused.ok == false and string.find(refused.error, "VR_VillagesLock", 1, true) ~= nil,
			refused.error
		)
		check("the refusal names the manual release", string.find(refused.error, "Destroy()", 1, true) ~= nil)
		check("the first build still runs on", coroutine.status(first) == "suspended")
		finishThread(first)
		check("lock is released after the build " .. second, storage:FindFirstChild("VR_VillagesLock") == nil)
		check(
			"the build finished, one record " .. second,
			storage.VR_Villages[NAME]:GetAttribute("State") == "done"
		)
		check("clear works afterwards " .. second, villages.clear(NAME).ok)
		check(
			"all is back after " .. second,
			difference(before, snapshot()) == nil,
			difference(before, snapshot())
		)
	end

	-- Stored things whose old folder is gone go to a same-named folder, plants beside the village.
	local made = villages.build(NAME, opts)
	check("build for the fallback", made.ok, made.error)
	local record = storage.VR_Villages[NAME]
	-- This plan stores no original house, so a stored building is shelved by hand, shaped like the tool's own box.
	local function shelve(thing: any, home: any, kind: string)
		local box = folder(home.Name, storage.VR_Villages[NAME].Lager)
		local link = Instance.new("ObjectValue")
		link.Name, link.Value, link.Parent = "Heimat", home, box
		local art = Instance.new("StringValue")
		art.Name, art.Value, art.Parent = "Art", kind, box
		thing.Parent = folder("Dinge", box)
	end
	local function shed(home: any): any
		local thing = Instance.new("Model")
		thing.Name = "Schuppen"
		part("Body", Vector3.one, CFrame.new(0, 9, 0), thing)
		shelve(thing, home, "other")
		return thing
	end
	local extra = folder("Extra", village)
	shed(extra)
	local homes, plantBoxes, otherBoxes = {}, {}, {}
	for _, box in record.Lager:GetChildren() do
		local home = box.Heimat.Value
		homes[box.Name] = home
		table.insert(if box.Art.Value == "plant" then plantBoxes else otherBoxes, box.Name)
		home.Parent = nil
	end
	check(
		"plants and originals were stored",
		#plantBoxes > 0 and #otherBoxes > 0,
		#plantBoxes .. "/" .. #otherBoxes .. " " .. #record.Lager:GetChildren()
	)
	local lost = villages.clear(NAME)
	check("clear with gone folders", lost.ok and lost.lost == 0 and lost.kept == 0, lost.error or lost.note)
	check("the record is gone when Lager is empty", storage:FindFirstChild("VR_Villages") == nil)
	local around = workspace.VierReiche["Umgebung_" .. NAME]
	for _, boxName in plantBoxes do
		local box = around:FindFirstChild(boxName)
		check("plants return to Umgebung/" .. boxName, box ~= nil and #box:GetChildren() > 0)
	end
	check("nothing was put into VierReiche_Natur", #workspace.VierReiche_Natur:GetChildren() == 0)
	for _, boxName in otherBoxes do
		local box = village:FindFirstChild(boxName)
		check("things return to the village/" .. boxName, box ~= nil and #box:GetChildren() > 0)
	end
	-- Clear, then rebuild: the old folders' leftovers join the recreated ones.
	for boxName, home in homes do
		local target = village:FindFirstChild(boxName) or around:FindFirstChild(boxName)
		if target then
			for _, child in home:GetChildren() do
				child.Parent = target
			end
		end
	end
	local again = villages.build(NAME, opts)
	check("rebuild after the fallback clear", again.ok, again.error)
	check("clear after the rebuild", villages.clear(NAME).ok)

	-- A same-named folder that already holds the same names: reported, not doubled.
	local seeded = villages.build(NAME, opts)
	check("build for the duplicate check", seeded.ok, seeded.error)
	local lonely = folder("Extra", village)
	shed(lonely)
	lonely.Parent = nil
	Instance.new("Model").Parent = folder("Extra", village)
	village.Extra:GetChildren()[1].Name = "Schuppen"
	local doubled = villages.clear(NAME)
	check(
		"same-named items are reported",
		doubled.ok and #doubled.duplicates > 0 and doubled.kept > 0,
		doubled.error
	)
	check("the record stays while things wait in Lager", storage.VR_Villages:FindFirstChild(NAME) ~= nil)

	-- The village itself is gone: restore refuses before any change, the record stays complete.
	storage.VR_Villages:Destroy()
	buildPlace()
	local built2 = villages.build(NAME, opts)
	check("build for the missing village", built2.ok, built2.error)
	shed(folder("Extra", village))
	local function recordShape(): string
		local lines = {}
		for _, inst in storage.VR_Villages[NAME]:GetDescendants() do
			local text = ""
			if inst:IsA("ObjectValue") then
				text = if inst.Value then inst.Value.Name else "nil"
			elseif inst:IsA("StringValue") then
				text = inst.Value
			end
			table.insert(lines, inst:GetFullName() .. "=" .. text)
		end
		table.sort(lines)
		return table.concat(lines, "\n")
	end
	local detached = village
	local shapeBefore = recordShape()
	detached.Parent = nil
	local missing = villages.clear(NAME)
	check("clear without the village is refused", missing.ok == false, tostring(missing.ok))
	check(
		"the refusal names the village",
		string.find(tostring(missing.error), NAME, 1, true) ~= nil,
		missing.error
	)
	check("the record is unchanged after the refusal", recordShape() == shapeBefore)
	detached.Parent = root

	-- A mover folder is gone while the village stays: refused as well, nothing destroyed.
	local buildingsGone = village.Buildings
	buildingsGone.Parent = nil
	local noBuildings = villages.clear(NAME)
	check("clear without Buildings is refused", noBuildings.ok == false)
	check(
		"the error names Buildings",
		string.find(tostring(noBuildings.error), "Buildings", 1, true) ~= nil,
		noBuildings.error
	)
	check("the record is unchanged after the Buildings refusal", recordShape() == shapeBefore)
	check("the build output is untouched", village:FindFirstChild("Kirchdorf") ~= nil)
	buildingsGone.Parent = village

	-- A record from before the Eltern field restores too.
	for _, entry in storage.VR_Villages[NAME].Bewegt:GetChildren() do
		local parentField = entry:FindFirstChild("Eltern")
		if parentField then
			parentField:Destroy()
		end
	end
	local oldFormat = villages.clear(NAME)
	check("an old-format record restores", oldFormat.ok and oldFormat.lost == 0, oldFormat.error)
	village.Extra:Destroy()
	check("the record is gone then", storage:FindFirstChild("VR_Villages") == nil)
	check("the place is as before", difference(before, snapshot()) == nil, difference(before, snapshot()))

	-- A single deleted mover is lost, not refused (its folder is still there). Destructive: the place is rebuilt.
	local built3 = villages.build(NAME, opts)
	check("build for the lost mover", built3.ok, built3.error)
	storage.VR_Villages[NAME].Bewegt:GetChildren()[1].Ziel.Value:Destroy()
	local oneLost = villages.clear(NAME)
	check("one deleted mover counts as lost", oneLost.ok and oneLost.lost == 1, oneLost.error)
	buildPlace()
end

-- Studio closes in the middle: the coroutine never comes back, only the record is there.
for _, stop in { 1, 40, 400 } do
	local thread = nil :: any
	local left = stop
	local original = villages.build
	local source = fs.readFile("tools/studio/vr_villages.luau")
	source = string.gsub(source, 'game:GetService%("CollectionService"%)', "tags")
	-- Every mover and every voxel run counts; at zero the build freezes.
	source = string.gsub(
		source,
		"\n\t\tfor _, mover in L%.movers do\n",
		"\n\t\tfor _, mover in L.movers do\n\t\t\tfreeze()\n",
		1
	)
	source = string.gsub(
		source,
		"\n\t\tfor _, run in L%.runs do\n",
		"\n\t\tfor _, run in L.runs do\n\t\t\tfreeze()\n",
		1
	)
	check("the freeze points exist " .. stop, select(2, string.gsub(source, "freeze%(%)", "")) == 2)
	local frozen = luau.load(source, {
		debugName = "frozen",
		environment = {
			game = place,
			tags = tags,
			workspace = workspace,
			Instance = Instance,
			CFrame = CFrame,
			Vector3 = Vector3,
			Enum = Enum,
			freeze = function()
				left -= 1
				if left <= 0 then
					coroutine.yield("frozen")
				end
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
			task = { wait = function() end },
		},
		injectGlobals = true,
	})()
	thread = coroutine.create(frozen.build)
	local _, state = coroutine.resume(thread, NAME, opts)
	check("frozen after " .. stop, state == "frozen", state)
	local record = storage:FindFirstChild("VR_Villages") and storage.VR_Villages:FindFirstChild(NAME)
	check("the record says building " .. stop, record and record:GetAttribute("State") == "building")
	check("a new build is refused " .. stop, original(NAME, opts).ok == false)
	check("the interrupted run left its lock " .. stop, storage:FindFirstChild("VR_VillagesLock") ~= nil)
	check("clear is refused while the lock is held " .. stop, villages.clear(NAME).ok == false)
	storage.VR_VillagesLock:Destroy() -- the manual release the message names
	check("clear after the interruption " .. stop, villages.clear(NAME).ok)
	check("all is back " .. stop, difference(before, snapshot()) == nil, difference(before, snapshot()))
end

-- ---------------------------------------------------------------------------------------------- refusals

-- A lake over a part of the village: fewer than 90 % of the buildings have ground.
local lakeX, lakeZ = atPlan(150, 60)
wet = { x = lakeX, z = lakeZ, r = 90 }
local few = villages.build(NAME, opts)
check(
	"fewer than 90 % is refused",
	not few.ok and string.find(few.error, "buildings can be placed") ~= nil,
	few.error
)
check("the refusal lists the reasons", few.unplaced ~= nil and next(few.unplaced) ~= nil)
wet = nil
check("the refused build changed nothing", difference(before, snapshot()) == nil)

-- The church is mandatory, even if everything else fits.
local churchX, churchZ = atPlan(10, 20)
wet = { x = churchX, z = churchZ, r = 12 }
local noChurch = villages.plan(NAME, opts)
check(
	"no village without its church",
	not noChurch.ok and string.find(noChurch.error, "church") ~= nil,
	noChurch.error
)
wet = nil

-- A start that is far from the old camps but next to a new one.
local target = nil
for _, row in plan.buildings do
	if row.source == "b29_env-hum-long-house" and row.original then
		target = row
	end
end
local dx, dz = target.x - CX, target.z - CZ
local length = math.sqrt(dx * dx + dz * dz)
local start = part(
	"RunStart_T",
	Vector3.one,
	CFrame.new(target.x + dx / length * 190, 9, target.z + dz / length * 190),
	root
)
start:AddTag("RunStart")
local near = villages.plan(NAME, opts)
check(
	"a start next to a new camp is refused",
	not near.ok and string.find(near.error, "start") ~= nil,
	(near.error or "ok") .. " " .. near.rulesBefore.startsTooClose .. "/" .. near.rulesAfter.startsTooClose
)
start:Destroy()

-- ---------------------------------------------------------------------------------------------- wooden houses

buildPlace()
local woodOpts = { data = data }
local unmounted = villages.plan(NAME, woodOpts)
check(
	"wooden houses must be mounted or switched off",
	not unmounted.ok and string.find(unmounted.error, "WoodHouses", 1, true) ~= nil,
	unmounted.error
)
local toolFolder = folder("_VR_Tools", storage)
for name, file in
	{
		WoodHouses = "vr_woodhouses",
		KitManifestWood = "vr_kit_manifest_wood",
		WoodHouseData = "vr_woodhouse_data",
	}
do
	local module = Instance.new("ModuleScript")
	module.Name = name
	module.Parent = toolFolder
	mounted[name] = load("tools/studio/" .. file .. ".luau")
end
local noKit = villages.build(NAME, woodOpts)
check(
	"no build without the bundle",
	not noKit.ok and string.find(noKit.error, "KitWoodhouse1", 1, true) ~= nil
)
do
	local kit = Instance.new("Model")
	kit.Name = "KitWoodhouse1"
	for _, list in { mounted.KitManifestWood.bundles[1].markers, mounted.KitManifestWood.bundles[1].meshes } do
		for _, mesh in list do
			local copy = Instance.new("MeshPart")
			copy.Name = mesh.name
			copy.Size = Vector3.new(table.unpack(mesh.size))
			copy.CFrame = CFrame.new(-40, 60, 12)
				* CFrame.Angles(0, 0.7, 0)
				* CFrame.new(Vector3.new(table.unpack(mesh.center)))
			copy.Parent = kit
		end
	end
	kit.Parent = storage
end
-- A tag on an original, to see that clear brings it back with the stored house.
for _, model in village.Buildings:GetChildren() do
	model:AddTag("EldoriaFx")
end
local woodBefore = snapshot()
local function storageNames(): string
	local names = {}
	for _, child in storage:GetChildren() do
		table.insert(names, child.Name)
	end
	table.sort(names)
	return table.concat(names, ",")
end
local storageBefore = storageNames()
local woodPlan = villages.plan(NAME, woodOpts)
check("wood plan", woodPlan.ok, woodPlan.error)
check(
	"wood plan writes nothing",
	difference(woodBefore, snapshot()) == nil and storageNames() == storageBefore
)

local function shape(root2: any): string
	local lines = {}
	for _, inst in root2:GetDescendants() do
		local list = inst:GetTags()
		local at = if inst:IsA("BasePart") then tostring(inst.CFrame) else ""
		table.insert(lines, inst:GetFullName() .. at .. table.concat(list, " "))
	end
	return table.concat(lines, "\n") -- in tree order: the build order counts
end
local woodBuilt = villages.build(NAME, woodOpts)
check("wood build", woodBuilt.ok, woodBuilt.error)
local yard = village:FindFirstChild("Kirchdorf")
local firstShape = shape(yard)
check(
	"the estimate counts every new instance",
	woodBuilt.newInstances >= #yard:GetDescendants(),
	woodBuilt.newInstances
)
check("the library is there while the village stands", storage:FindFirstChild("VR_WoodLib") ~= nil)

local woodHouses, stoneHouses, fishers, wrongSlot = 0, 0, 0, nil
local keyOf = {}
for _, row in data[NAME].buildings do
	local f = string.split(row, "|")
	keyOf[f[1]] = f[2]
end
for _, row in woodBuilt.buildings do
	if row.wood then
		woodHouses += 1
		if row.wood == "house-f" then
			fishers += 1
			wrongSlot = if keyOf[row.id] ~= "h_log" then row.id else wrongSlot
		end
	elseif row.kit == "env-hum-stone-cottage" then
		stoneHouses += 1
	end
end
check("mostly wooden houses", woodHouses >= 30, woodHouses)
check("a few stone houses stay", stoneHouses >= 3 and stoneHouses < woodHouses / 3, stoneHouses)
check("the fisher hut stands in log slots only", fishers >= 1 and wrongSlot == nil, wrongSlot or fishers)
check("all six kinds are used", next(woodBuilt.wood.kinds) ~= nil and (function()
	for id in mounted.WoodHouseData.houses do
		if not woodBuilt.wood.kinds[id] then
			return false
		end
	end
	return true
end)())
check("still 90 % of the plan", woodBuilt.share >= 0.9, woodBuilt.share)
check("hay of the wooden kit", woodBuilt.wood.hay > 3, woodBuilt.wood.hay)

-- Tags survive on the openables and nowhere else.
local openables, badOpenable, strayTag = 0, nil, nil
for _, inst in yard:GetDescendants() do
	if inst:HasTag("EldoriaOpenable") then
		openables += 1
		local leaf = inst:FindFirstChild("Leaf1")
		if not (leaf and leaf:FindFirstChild("Hinge") and inst:FindFirstChild("Collider")) then
			badOpenable = inst:GetFullName()
		end
	elseif #inst:GetTags() > 0 or inst.Name == "SpawnPoint" then
		strayTag = inst:GetFullName()
	end
end
local expected = 0
for _, row in woodBuilt.buildings do
	expected += if row.wood then #mounted.WoodHouseData.houses[row.wood].openables else 0
end
check(
	"every door and shutter keeps its tag",
	openables == expected and openables > 60,
	openables .. "/" .. expected
)
check("openables are complete", badOpenable == nil, badOpenable)
check("no other tags or markers in the output", strayTag == nil, strayTag)

-- Houses: door side to the street, on the ground, no overlaps.
local woodRects, badHouse = {}, nil
for _, row in woodBuilt.buildings do
	local parent = if row.original then village.Buildings else yard.Buildings
	local model = parent:FindFirstChild(if row.original then row.source else row.id .. "_" .. row.kit)
	local foundation = model:FindFirstChild("Foundation")
	table.insert(woodRects, { id = row.id, model = model, frame = foundation.CFrame, size = foundation.Size })
	if row.wood then
		local slot, out2 = slots[row.id], foundation.CFrame.ZVector
		if out2.X * (slot.x - slot.cx) + out2.Z * (slot.z - slot.cz) <= 0 then
			badHouse = row.id .. " looks away"
		end
		if math.abs(foundation.CFrame.Position.Y + foundation.Size.Y / 2 - 8) > 0.01 then
			badHouse = row.id .. " is not on the ground"
		end
		local door = foundation.CFrame * model:GetAttribute("DoorPoint")
		local miss = math.sqrt((door.X - slot.x) ^ 2 + (door.Z - slot.z) ^ 2)
		if math.abs(miss - row.doorError) > 0.05 or miss > 8 then
			badHouse = string.format("%s: door %.2f off, reported %.2f", row.id, miss, row.doorError)
		end
	end
end
for i, a in woodRects do
	for k, b in woodRects do
		if i < k then
			for x = -0.5, 0.5, 0.1 do
				for z = -0.5, 0.5, 0.1 do
					local p = b.frame:Inverse() * (a.frame * Vector3.new(x * a.size.X, 0, z * a.size.Z))
					if math.abs(p.X) < b.size.X / 2 and math.abs(p.Z) < b.size.Z / 2 then
						badHouse = a.id .. " in " .. b.id
					end
				end
			end
		end
	end
end
check("wooden houses stand right", badHouse == nil, badHouse)

-- Replaced originals are stored; loot is inside a house on its floor, camps are outside.
check("originals were replaced", #woodBuilt.wood.replaced > 0, #woodBuilt.wood.replaced)
local stillThere = nil
for _, row in woodBuilt.wood.replaced do
	stillThere = if village.Buildings:FindFirstChild(row.model) then row.model else stillThere
end
check("replaced originals are stored", stillThere == nil, stillThere)
check("all markers are still there with wood", #village.Markers:GetChildren() == 6)
local inWood = 0
for _, marker in village.Markers:GetChildren() do
	local host = nil
	for _, rect in woodRects do
		local p = rect.frame:Inverse() * marker.CFrame.Position
		if math.abs(p.X) < rect.size.X / 2 and math.abs(p.Z) < rect.size.Z / 2 then
			host = rect
		end
	end
	if marker:HasTag("LootContainer") then
		check("loot is in a house " .. marker.Name, host ~= nil)
		local id = host and host.model:GetAttribute("House")
		if id then
			inWood += 1
			local p = host.frame:PointToObjectSpace(marker.CFrame.Position)
			local spot = host.model:GetAttribute("ChestSpot")
			local away = math.sqrt((p.X - spot.X) ^ 2 + (p.Z - spot.Z) ^ 2)
			check("loot is at the chest spot " .. marker.Name, away < 6.5, away)
			local top = host.frame.Position.Y + host.size.Y / 2 + spot.Y
			check(
				"loot is above the floor " .. marker.Name,
				math.abs(marker.CFrame.Position.Y - top - 1) < 0.05
			)
		end
	else
		check("camp is outside " .. marker.Name, host == nil, host and host.id)
		-- It still guards the house of its loot.
		local loot = nil
		for _, other in village.Markers:GetChildren() do
			if
				other:HasTag("LootContainer")
				and other:GetAttribute("GuardSite") == marker:GetAttribute("GuardSite")
			then
				loot = other
			end
		end
		local away = (loot.CFrame.Position - marker.CFrame.Position).Magnitude
		check("camp is near its loot " .. marker.Name, away < 70, away)
	end
end
check("loot moved into wooden houses", inWood > 0, inWood)
check(
	"rules did not get worse with wood",
	woodBuilt.rulesAfter.sitesTooClose <= woodBuilt.rulesBefore.sitesTooClose
)

local woodCleared = villages.clear(NAME)
check("wood clear", woodCleared.ok and woodCleared.lost == 0, woodCleared.error)
check(
	"wood clear restores everything exactly",
	difference(woodBefore, snapshot()) == nil,
	difference(woodBefore, snapshot())
)
check("wood clear removes the library and the record", storageNames() == storageBefore, storageNames())

local secondBuild = villages.build(NAME, woodOpts)
check(
	"the second build is the same",
	secondBuild.ok and shape(village.Kirchdorf) == firstShape,
	secondBuild.error
)
villages.clear(NAME)

-- An error in the middle is rolled back, the library too.
swapsLeft = 100
check("a failing wood build reports it", villages.build(NAME, woodOpts).ok == false)
swapsLeft = math.huge
villages.clear(NAME) -- the rollback itself was stopped too
check(
	"nothing is left of it with wood",
	difference(woodBefore, snapshot()) == nil and storageNames() == storageBefore
)

-- The size limit with the measured size of the new things: 97 MB of terrain and 3 MB of village.
local measured = {}
roblox.implementMethod("SerializationService", "SerializeInstancesAsync", function(_, list)
	table.insert(measured, list[1].Name)
	local size = if list[1]:IsA("Terrain") then 97 elseif list[1].Name == "Kirchdorf" then 3 else 0
	return buffer.create(size * 1000000)
end)
local tooBig = villages.build(NAME, woodOpts)
check(
	"99 MB are refused with the measured size",
	not tooBig.ok and string.find(tooBig.error, "refused: the map would measure 100", 1, true) ~= nil,
	tooBig.error
)
check(
	"bundle and library are measured",
	table.find(measured, "KitWoodhouse1") and table.find(measured, "VR_WoodLib")
)
check(
	"the refusal leaves nothing",
	difference(woodBefore, snapshot()) == nil and storageNames() == storageBefore
)
print(
	string.format(
		"wood: %d houses, %d stone, %d hay, %d replaced, %d new instances",
		woodHouses,
		stoneHouses,
		woodBuilt.wood.hay,
		#woodBuilt.wood.replaced,
		woodBuilt.newInstances
	)
)
finish()
