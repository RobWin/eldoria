-- Run: lune run tests/studio-tools/ambience.test.luau
-- Dry run of tools/studio/vr_ambience.luau next to the landmarks that the other tools really build, on a synthetic
-- terrain (a lake at the town, a river between the wardens) and with made-up uploads. No Studio: the look, the real
-- uploads, the particles, the real terrain and the frame rate are not covered.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("ambience")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum

local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local storage = place:GetService("ServerStorage")
Instance.new("Terrain").Parent = workspace
workspace.FallenPartsDestroyHeight = -500

-- ---------------------------------------------------------------------------------------------- terrain

local FORT = { x = 1300, y = 150, z = -4400, yaw = 315 }
local fortFrame = CFrame.new(FORT.x, FORT.y, FORT.z) * CFrame.Angles(0, math.rad(FORT.yaw), 0)
local fortInverse = fortFrame:Inverse()
local river, lake = nil :: any, nil :: any
-- Height and material of the surface, and of the bed below water.
local function ground(x: number, z: number): (number, any, number)
	if math.abs(x - FORT.x) < 1200 and math.abs(z - FORT.z) < 1200 then
		local d = -(fortInverse * Vector3.new(x, FORT.y, z)).Z
		local y = FORT.y + (if d < -60 then -14 else 20)
		return y, Enum.Material.Rock, y
	end
	if river then
		local across = (x - river.x) * river.nx + (z - river.z) * river.nz
		if math.abs(across) < 30 and math.abs(x - river.x) + math.abs(z - river.z) < 600 then
			return 0, Enum.Material.Water, -8
		end
	end
	if lake and z > lake.z and math.abs(x - lake.x) < 700 then
		return lake.y, Enum.Material.Water, lake.y - math.min((z - lake.z) * 0.3, 12)
	end
	if (x + 5920) ^ 2 + (z + 1960) ^ 2 < 700 ^ 2 then
		return 6, Enum.Material.Grass, 6
	end
	local y = 20 + math.sin(x / 70) * 2 + math.cos(z / 90) * 2
	return y, if x > 4000 then Enum.Material.Basalt else Enum.Material.Grass, y
end

-- Solid parts in a grid, for the short rays indoors; filled when the landmarks stand.
local solids: { [number]: { any } } = {}
local function halfOf(part: any): any
	local cf, size = part.CFrame, part.Size
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	return Vector3.new(
		(math.abs(r.X) * size.X + math.abs(u.X) * size.Y + math.abs(l.X) * size.Z) / 2,
		(math.abs(r.Y) * size.X + math.abs(u.Y) * size.Y + math.abs(l.Y) * size.Z) / 2,
		(math.abs(r.Z) * size.X + math.abs(u.Z) * size.Y + math.abs(l.Z) * size.Z) / 2
	)
end
local function readSolids()
	table.clear(solids)
	for _, part in workspace:GetDescendants() do
		if part:IsA("BasePart") and part.ClassName ~= "Terrain" and part.CanCollide then
			local at, half = part.CFrame.Position, halfOf(part)
			local entry = { part = part, inverse = part.CFrame:Inverse(), half = part.Size / 2 }
			for ix = math.floor((at.X - half.X) / 16), math.floor((at.X + half.X) / 16) do
				for iz = math.floor((at.Z - half.Z) / 16), math.floor((at.Z + half.Z) / 16) do
					local key = ix * 65536 + iz
					solids[key] = solids[key] or {}
					table.insert(solids[key], entry)
				end
			end
		end
	end
end
local function solidAt(p: any): any
	for _, solid in solids[math.floor(p.X / 16) * 65536 + math.floor(p.Z / 16)] or {} do
		local q, h = solid.inverse * p, solid.half
		if math.abs(q.X) < h.X and math.abs(q.Y) < h.Y and math.abs(q.Z) < h.Z then
			if solid.part.ClassName ~= "WedgePart" or q.Y / h.Y < q.Z / h.Z then
				return solid.part
			end
		end
	end
	return nil
end

roblox.implementMethod("WorldRoot", "Raycast", function(_, from, way, params)
	if way.Y < -100 then
		local y, material, bed = ground(from.X, from.Z)
		if params and params.IgnoreWater and material == Enum.Material.Water then
			y, material = bed, Enum.Material.Mud
		end
		return {
			Position = Vector3.new(from.X, y, from.Z),
			Material = material,
			Normal = Vector3.yAxis,
		}
	end
	for t = 0, 1, 0.0125 do
		local p = from + way * t
		if solidAt(p) then
			return { Position = p, Material = Enum.Material.Slate, Normal = Vector3.yAxis }
		end
	end
	return nil
end)
local natureQueries = 0
roblox.implementMethod("WorldRoot", "GetPartBoundsInRadius", function(_, at, radius, params)
	natureQueries += 1
	local out = {}
	for _, root in params.FilterDescendantsInstances do
		for _, part in root:GetDescendants() do
			if
				part:IsA("BasePart")
				and (part.CFrame.Position - at).Magnitude < part.Size.Magnitude / 2 + radius
			then
				table.insert(out, part)
			end
		end
	end
	return out
end)
roblox.implementMethod("Terrain", "FillBlock", function() end)
roblox.implementMethod("Terrain", "CopyRegion", function(_, region)
	local saved = Instance.new("Folder")
	saved:SetAttribute("Size", region.Max - region.Min + Vector3.one)
	return saved
end)
roblox.implementProperty("Folder", "SizeInCells", function(self)
	return self:GetAttribute("Size")
end, function() end)
local running = false
roblox.implementMethod("RunService", "IsRunning", function()
	return running
end)
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)
roblox.implementMethod("Model", "GetExtentsSize", function(self)
	return self:FindFirstChildWhichIsA("BasePart").Size
end)
roblox.implementMethod("PVInstance", "GetPivot", function(self)
	return if self:IsA("Model") then self:FindFirstChildWhichIsA("BasePart").CFrame else self.CFrame
end)
roblox.implementMethod("CollectionService", "GetTagged", function(_, tag)
	local out = {}
	for _, inst in workspace:GetDescendants() do
		if inst:HasTag(tag) then
			table.insert(out, inst)
		end
	end
	return out
end)
local megabytes = 5
roblox.implementMethod("SerializationService", "SerializeInstancesAsync", function()
	return buffer.create(megabytes * 1000000)
end)

-- ---------------------------------------------------------------------------------------------- the other tools

local shared = Instance.new("Folder")
shared.Name = "Eldoria"
shared.Parent = place:GetService("ReplicatedStorage")
local navModule = Instance.new("ModuleScript")
navModule.Name = "NavRealmData"
navModule.Parent = shared
local nav = luau.load(fs.readFile("src/shared/Eldoria/NavRealmData.luau"), { debugName = "NavRealmData" })()

local function load(path: string, patch: ((string) -> string)?): any
	local source = string.gsub(
		fs.readFile(path),
		'game:GetService%("CollectionService"%):AddTag%(part, tag%)',
		"part:AddTag(tag)"
	)
	local function params()
		return {}
	end
	return luau.load(if patch then patch(source) else source, {
		debugName = path,
		environment = {
			game = place,
			workspace = workspace,
			Instance = Instance,
			CFrame = CFrame,
			Vector2 = roblox.Vector2,
			Vector3 = Vector3,
			Vector3int16 = Vector3,
			Region3int16 = {
				new = function(a, b)
					return { Min = a, Max = b }
				end,
			},
			Color3 = roblox.Color3,
			ColorSequence = roblox.ColorSequence,
			NumberRange = roblox.NumberRange,
			NumberSequence = roblox.NumberSequence,
			NumberSequenceKeypoint = roblox.NumberSequenceKeypoint,
			Enum = Enum,
			RaycastParams = { new = params },
			OverlapParams = { new = params },
			task = { wait = function() end },
			require = function()
				return nav
			end,
			print = function() end,
		},
		injectGlobals = true,
	})()
end
local function export(code: string): (string) -> string
	return function(source)
		return (string.gsub(source, "return M%s*$", code .. "\nreturn M"))
	end
end

local ambience = load("tools/studio/vr_ambience.luau", export("M.catalog, M.effects = PLANTS, EFFECTS"))
local elfCity = load("tools/studio/vr_elfcity.luau")
local dwarfCity = load("tools/studio/vr_dwarfcity.luau")
local halls = load("tools/studio/vr_dwarfhalls.luau")
local strongholds = load(
	"tools/studio/vr_strongholds.luau",
	export("M.sink, M.construct, M.encode = newSink, construct, encodeSite")
)
local realm = load("tools/studio/vr_realmplace.luau", function(source)
	return export("M.sites = SITES")((string.gsub(source, "coverGrass%(name, found%[name%]%.site%)", "0")))
end)

local empty = ambience.plan()
check("a place without landmarks is refused", empty.ok == false, empty.error)

local function library(name: string, manifest: any)
	local lib = Instance.new("Folder")
	lib.Name = name
	for _, bundle in manifest.bundles do
		for _, mesh in bundle.meshes do
			local model = mesh.module and lib:FindFirstChild(mesh.module)
			if mesh.module and model == nil then
				model = Instance.new("Model")
				model.Name = mesh.module
				model.Parent = lib
			end
			if model then
				local part = Instance.new("MeshPart")
				part.Name = mesh.name
				part.Size = Vector3.new(table.unpack(mesh.size))
				part.CFrame =
					CFrame.new(Vector3.new(table.unpack(mesh.center)) - Vector3.new(table.unpack(mesh.pivot)))
				part.Anchored = true
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.Parent = model
			end
		end
	end
	lib.Parent = storage
end
library("VR_KitLib", load("tools/studio/vr_kit_manifest.luau"))
local manifest2 = load("tools/studio/vr_kit_manifest2.luau")
for _, bundle in manifest2.bundles do
	local model = Instance.new("Model")
	model.Name = ({ town = "KitTown1", fort = "KitFort1", mark = "KitMark1" })[bundle.kit]
	for _, list in { bundle.markers, bundle.meshes } do
		for _, mesh in list do
			local part = Instance.new("MeshPart")
			part.Name = mesh.name
			part.Size = Vector3.new(table.unpack(mesh.size))
			part.CFrame = CFrame.new(Vector3.new(table.unpack(mesh.center)))
			part.Parent = model
		end
	end
	model.Parent = storage
end

local world = Instance.new("Folder")
world.Name = "VierReiche"
world.Parent = workspace
local function built(name: string, result: any)
	check("landmark " .. name, result.ok, result.error)
end
built("elf city", elfCity.build())
local warden = realm.sites.wardens[1]
river =
	{ x = warden.x, z = warden.z, nx = math.sin(math.rad(warden.yaw)), nz = math.cos(math.rad(warden.yaw)) }
built("kit 2", realm.prepare(manifest2, load("tools/studio/vr_kit_collision.luau")))
local kingdoms = realm.build(nil, { town = { x = 1117, z = 6608, yaw = 0 } })
built("town, fortress and wardens", kingdoms)
local town = kingdoms.sites.town
lake = { x = town.x, z = town.z + 60, y = 20.5 }

local fortress = Instance.new("Folder")
fortress.Name = "VierReiche_Festung"
fortress.Parent = workspace
fortress:SetAttribute("Site_Nachtstollen", strongholds.encode(FORT))
strongholds.construct(strongholds.sink(fortress, false), { id = "Nachtstollen", site = FORT })
built("dwarf halls", halls.build())
built("dwarf city", dwarfCity.build())

-- Landscape: one solid trunk in the elf city, a footpath near the fortress.
local nature = Instance.new("Folder")
nature.Name = "VierReiche_Natur"
nature.Parent = workspace
local trunk = Instance.new("Part")
trunk.Size = Vector3.new(30, 30, 30)
trunk.CFrame = CFrame.new(-5920 + 250, 10, -1960 + 60)
trunk.Parent = nature
local footpaths = Instance.new("Folder")
footpaths.Name = "orcs_Pfade"
footpaths.Parent = nature
local fort = kingdoms.sites.fortress
local footpath = { fort.x - 300, fort.z - 260, fort.x + 300, fort.z - 240 }
local record = Instance.new("StringValue")
record.Name = "Pfad_1"
record.Value = table.concat(footpath, ",")
record.Parent = footpaths
readSolids()

-- ---------------------------------------------------------------------------------------------- uploads

local byId = {}
for name, spec in ambience.catalog do
	byId[spec[1]] = { name = name, size = Vector3.new(spec[2], spec[4], spec[3]) }
end
local loads, extra, refuse = 0, 0, nil :: string?
roblox.implementMethod("AssetService", "LoadAssetAsync", function(_, id)
	local entry = byId[id] or error("unknown asset " .. tostring(id))
	assert(entry.name ~= refuse, "no permission")
	loads += 1
	local outer, model, part = Instance.new("Model"), Instance.new("Model"), Instance.new("MeshPart")
	part.Size = entry.size
	part.CFrame = CFrame.new(40, 7 + entry.size.Y / 2, -12)
	Instance.new("SurfaceAppearance").Parent = part
	Instance.new("Script").Parent = part
	for index = 1, extra do
		local more = Instance.new("MeshPart")
		more.Name = "extra" .. index
		more.Size = Vector3.one * 0.2
		more.CFrame = part.CFrame
		more.Parent = model
	end
	Instance.new("Script").Parent = model
	part.Parent = model
	model.Parent = outer
	return outer
end)
roblox.implementMethod("InsertService", "LoadAsset", function()
	error("no permission")
end)

local opts = { elfCity = elfCity }
local function count(): number
	return #workspace:GetDescendants()
end
local before = count()
local plan = ambience.plan(opts)
check("plan", plan.ok, plan.error)
check("plan writes and loads nothing", count() == before and loads == 0)
check("every area is planned", next(plan.skipped) == nil, next(plan.skipped))
check("the plan is within the cap", plan.maxInstances <= 8000, plan.maxInstances)

megabytes = 20
local heavy = ambience.build(opts)
check(
	"a full place is refused",
	heavy.ok == false and string.find(heavy.error, "hard stop") ~= nil,
	heavy.error
)
check("the refused build leaves nothing", count() == before)
megabytes = 5
running = true
check("no build during a playtest", ambience.build(opts).ok == false and ambience.clear().ok == false)
running = false

local result = ambience.build(opts)
check("build", result.ok, result.error)
if not result.ok then
	finish()
	return
end
local out = workspace:FindFirstChild("Ambiente_VierReiche")
check("instances are counted", result.instances == 1 + #out:GetDescendants(), result.instances)
check(
	"at most 8000 instances",
	result.instances <= 8000 and count() - before == result.instances,
	result.instances
)
check("nothing is missing", next(result.missing) == nil and result.dropped == 0, result.dropped)
check("the plan holds", result.plants == plan.plants and result.emitters == plan.emitters)
local again = ambience.build(opts)
check("a second build adds nothing", again.ok == false and count() - before == result.instances, again.error)

-- ---------------------------------------------------------------------------------------------- what was built

local loose, scripted, badEffect = nil, nil, nil
local fires = 0
local plants: { any } = {}
for _, inst in out:GetDescendants() do
	if inst:IsA("BasePart") then
		if inst.CanCollide or inst.CanTouch or inst.CanQuery or inst.CastShadow or not inst.Anchored then
			loose = inst.Name
		end
		if inst.ClassName == "MeshPart" then
			local at = inst.CFrame.Position
			table.insert(plants, {
				name = inst.Name,
				area = inst.Parent.Name,
				at = at,
				foot = at.Y - inst.Size.Y / 2,
				r = math.max(inst.Size.X, inst.Size.Z) / 2,
			})
		elseif inst.Transparency ~= 1 then
			loose = "visible emitter " .. inst.Name
		end
	elseif inst:IsA("LuaSourceContainer") then
		scripted = inst.Name
	elseif inst:IsA("ParticleEmitter") then
		if inst.Rate > 6 or string.find(inst.Texture, "^rbxasset://textures/particles/") == nil then
			badEffect = inst.Name
		end
		if inst.Name ~= "embers" and inst.Name ~= "smoke" and inst.Name ~= "mist" then
			badEffect = "ambient mote " .. inst.Name -- only mist, embers and smoke; no fireflies, dust or leaves
		end
		fires += 1
	elseif inst:IsA("Light") and (inst.Shadows or inst.Range > 16) then
		badEffect = "light"
	end
end
check("anchored, without collision, touch, query and shadow", loose == nil, loose)
check("scripts of the uploads are dropped", scripted == nil, scripted)
check("few particles, built-in textures, small lights", badEffect == nil, badEffect)
check("all plants are there", #plants == result.plants, #plants)
check("only mist, smoke and embers remain", fires > 0 and fires == result.emitters, fires)

local document = fs.readFile("assets/catalog/roblox-vegetation-asset-ids.md")
local unknown = nil
for name, spec in ambience.catalog do
	if string.find(document, `| env-veg-{name} | {string.format("%d", spec[1])} |`, 1, true) == nil then
		unknown = name
	end
end
check("every upload is in the asset catalogue", unknown == nil, unknown)

-- Clearances, computed apart from the tool.
local function segment(ax: number, az: number, bx: number, bz: number, p: any): number
	local dx, dz = bx - ax, bz - az
	local t = math.clamp(((p.X - ax) * dx + (p.Z - az) * dz) / (dx * dx + dz * dz), 0, 1)
	return math.sqrt((p.X - ax - dx * t) ^ 2 + (p.Z - az - dz * t) ^ 2)
end
local spots = {}
for _, inst in workspace:GetDescendants() do
	if inst.Name == "SpawnPoint" or string.sub(inst.Name, 1, 14) == "LootContainer_" then
		table.insert(spots, inst.CFrame.Position)
	end
end
local city = elfCity.plan()
local onPath, onSpot, inside, floating = nil, nil, nil, nil
for _, plant in plants do
	local at = plant.at
	local text = string.format("%s %s %.0f, %.0f, %.0f", plant.area, plant.name, at.X, at.Y, at.Z)
	if plant.area == "elfcity" then
		for _, path in city.paths do
			for index = 1, #path.points - 1 do
				local p, q = path.points[index], path.points[index + 1]
				if segment(p[1], p[2], q[1], q[2], at) < (if path.id == "Weg_Allee" then 7 else 4.5) then
					onPath = path.id .. " " .. text
				end
			end
		end
	elseif plant.area == "fortress" then
		if segment(footpath[1], footpath[2], footpath[3], footpath[4], at) < 2.5 then
			onPath = "footpath " .. text
		end
	end
	for _, spot in spots do
		if (spot - Vector3.new(at.X, spot.Y, at.Z)).Magnitude < 3 and math.abs(spot.Y - at.Y) < 8 then
			onSpot = text
		end
	end
	if solidAt(Vector3.new(at.X, plant.foot + 0.9, at.Z)) then
		inside = text .. " in " .. solidAt(Vector3.new(at.X, plant.foot + 0.9, at.Z)).Name
	end
	if plant.area == "karsgrund" or plant.area == "halls" then
		if solidAt(Vector3.new(at.X, plant.foot - 0.3, at.Z)) == nil then
			floating = text
		end
	else
		local y, material, bed = ground(at.X, at.Z)
		local wet = material == Enum.Material.Water
		if
			math.abs(plant.foot - (if wet then bed else y)) > 0.35
			or (wet and (plant.area ~= "lake" or y - bed > 2))
		then
			floating = text
		end
	end
end
check("paths stay free", onPath == nil, onPath)
check("guards and chests stay free", onSpot == nil, onSpot)
check("no plant stands in a wall", inside == nil, inside)
check("every plant stands on the ground", floating == nil, floating)
check("the trunk of the landscape is avoided", natureQueries > 0 and solidAt(trunk.CFrame.Position) == trunk)
for _, plant in plants do
	local away = plant.at - trunk.CFrame.Position
	if math.abs(away.X) < 15 and math.abs(away.Z) < 15 then
		inside = plant.name
	end
end
check("no plant in a rock of the landscape", inside == nil, inside)

-- Doors: a lane 6 wide and 6 deep on both sides of every opening of the halls houses, the town gates, the fortress gate.
local blocked = nil
local function lane(name: string, frame: any, x0: number, x1: number, z0: number, z1: number)
	local inverse = frame:Inverse()
	for _, plant in plants do
		local p = inverse * plant.at
		if p.X > x0 and p.X < x1 and p.Z > z0 and p.Z < z1 and math.abs(p.Y) < 14 then
			blocked = name .. ": " .. plant.name
		end
	end
end
for _, house in halls.layout().houses do
	local middle = (house.x0 + house.x1) / 2
	lane(house.id, fortFrame, middle - 3, middle + 3, -house.door - 6, -house.door + 6)
end
for _, door in { { 0, 178 }, { 0, 330 }, { 0, 82 }, { -77, 210 }, { 77, 210 }, { -77, 296 }, { 77, 296 } } do
	lane("hall door", fortFrame, door[1] - 6, door[1] + 6, -door[2] - 6, -door[2] + 6)
end
local townFrame = CFrame.new(town.x, town.y, town.z) * CFrame.Angles(0, math.rad(town.yaw), 0)
lane("town gates", townFrame, -12, 12, -140, 120)
local gate = CFrame.new(fort.x, fort.y, fort.z) * CFrame.Angles(0, math.rad(fort.yaw), 0)
lane("fortress gate", gate, -39, -9, 85, 180)
check("doors and gates stay free", blocked == nil, blocked)

-- Lintels of the dwarf city: the space right below every house door.
local lintels = 0
blocked = nil
for _, part in workspace:FindFirstChild("VierReiche_Karsgrund"):GetDescendants() do
	if
		part.ClassName == "Part"
		and math.abs(part.Size.X - 8) < 0.01
		and math.abs(part.Size.Y - 16) < 0.01
	then
		lintels += 1
		lane("house door", part.CFrame * CFrame.new(0, -18, 0), -4, 4, -5, 5)
	end
end
check("house doors of the dwarf city stay free", blocked == nil and lintels >= 30, blocked or lintels)

-- Natural groups: far more plants have a close neighbour than on an even grid of the same number.
for name, area in result.areas do
	check(name .. " has plants and air", area.plants >= 60 and area.emitters + area.plants > 60, area.plants)
end
local close, elves = 0, {}
for _, plant in plants do
	if plant.area == "elfcity" then
		table.insert(elves, plant.at)
	end
end
for index, at in elves do
	for other, beside in elves do
		if other ~= index and (at - beside).Magnitude < 9 then
			close += 1
			break
		end
	end
end
check("plants stand in groups", close / #elves > 0.7, close / #elves)

-- ---------------------------------------------------------------------------------------------- clear and repeat

local function print3(at: any): string
	return string.format("%.3f,%.3f,%.3f", at.X, at.Y, at.Z)
end
local first = {}
for index, plant in plants do
	first[index] = plant.name .. print3(plant.at)
end
local cleared = ambience.clear()
check(
	"clear removes exactly the output",
	cleared.ok and cleared.removed == result.instances and count() == before
)
check("clear twice is harmless", ambience.clear().removed == 0 and count() == before)
local repeated = ambience.build(opts)
local same, index = repeated.ok and repeated.instances == result.instances, 0
for _, inst in workspace:FindFirstChild("Ambiente_VierReiche"):GetDescendants() do
	if inst.ClassName == "MeshPart" then
		index += 1
		same = same and first[index] == inst.Name .. print3(inst.CFrame.Position)
	end
end
check("the same again after clear", same, repeated.error)
ambience.clear()

-- One upload fails, the others have more instances than planned.
refuse, extra = "fern-a", 3
local fat = ambience.build(opts)
check(
	"a missing upload is reported",
	fat.ok and fat.missing["fern-a"] ~= nil and fat.missing["fern-b"] == nil
)
check(
	"heavier uploads stay below the cap",
	fat.ok and fat.instances <= 8000 and fat.dropped > 0,
	fat.instances
)
ambience.clear()
check("nothing is left at the end", count() == before)

for name, area in result.areas do
	print(
		string.format(
			"%s: %d plants, %d emitters, %d lights, %d instances",
			name,
			area.plants,
			area.emitters,
			area.lights,
			area.instances
		)
	)
end
print("total " .. result.instances .. " instances")
finish()
