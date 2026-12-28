-- Run: lune run tests/studio-tools/showcase.test.luau
-- Dry run of tools/studio/vr_showcase.luau with the real vr_villages, vr_elfcity and vr_kitplace on a made-up
-- Silberwurzel. Not covered: the real village and its kit names, looks, physics, the engine's terrain and real sizes.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("showcase")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum
local NAME = "village_silberwurzel"
local CX, CZ = -4708, -2898
local GROUND = 8

local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local storage = place:GetService("ServerStorage")
Instance.new("Terrain").Parent = workspace

-- ---------------------------------------------------------------------------------------------- engine stand-ins

-- Flat terrain: solid below 8 studs, one material per column; a pond in the north-west, a paved square in the middle.
local painted: { [string]: any } = {}
local function materialAt(ix: number, iz: number): any
	local known = painted[ix .. "," .. iz]
	if known then
		return known
	end
	local x, z = ix * 4 + 2 - CX, iz * 4 + 2 - CZ
	if (x + 260) ^ 2 + (z + 260) ^ 2 < 60 ^ 2 then
		return Enum.Material.Water
	elseif math.abs(x) < 14 and math.abs(z) < 14 then
		return Enum.Material.Cobblestone
	end
	return Enum.Material.Ground
end
roblox.implementMethod("WorldRoot", "Raycast", function(_, from, way)
	if way.Y == 0 then
		return nil
	end
	return {
		Position = Vector3.new(from.X, GROUND, from.Z),
		Material = materialAt(from.X // 4, from.Z // 4),
	}
end)
local paintCalls, stopPaint, wrongPaint = 0, nil :: number?, nil :: string?
roblox.implementMethod("Terrain", "ReplaceMaterial", function(_, region, resolution, from, to)
	paintCalls += 1
	if paintCalls == stopPaint then
		error("stopped by the test")
	end
	local low, high = region.CFrame.Position - region.Size / 2, region.CFrame.Position + region.Size / 2
	if resolution ~= 4 or low.X % 4 ~= 0 or low.Y % 4 ~= 0 or low.Z % 4 ~= 0 or low.Y > 4 or high.Y < 8 then
		wrongPaint = tostring(low) .. " " .. tostring(high)
	end
	for ix = low.X // 4, high.X // 4 - 1 do
		for iz = low.Z // 4, high.Z // 4 - 1 do
			if materialAt(ix, iz) == from then
				painted[ix .. "," .. iz] = to
			end
		end
	end
end)
roblox.implementMethod("Terrain", "ReadVoxels", function(_, region)
	local low, size = region.CFrame.Position - region.Size / 2, region.Size / 4
	local materials, amounts = {}, {}
	for i = 1, size.X do
		materials[i], amounts[i] = {}, {}
		for j = 1, size.Y do
			materials[i][j], amounts[i][j] = {}, {}
			for k = 1, size.Z do
				local solid = low.Y // 4 + j - 1 < 2
				materials[i][j][k] = if solid
					then materialAt(low.X // 4 + i - 1, low.Z // 4 + k - 1)
					else Enum.Material.Air
				amounts[i][j][k] = if solid then 1 else 0
			end
		end
	end
	return materials, amounts
end)
local copies: { [any]: any } = {}
local copyId = 0
roblox.implementMethod("Terrain", "CopyRegion", function(_, region)
	local a, b = region.Min, region.Max
	local out, cells = Instance.new("TerrainRegion"), {}
	for ix = a.X, b.X do
		for iz = a.Z, b.Z do
			cells[(ix - a.X) .. "," .. (iz - a.Z)] = materialAt(ix, iz)
		end
	end
	copyId += 1
	out:SetAttribute("TestId", copyId)
	copies[copyId] = {
		cells = cells,
		size = Vector3.new(b.X - a.X + 1, b.Y - a.Y + 1, b.Z - a.Z + 1),
	}
	return out
end)
local pasteBroken = false
roblox.implementMethod("Terrain", "PasteRegion", function(_, saved, corner)
	if pasteBroken then
		return
	end
	for key, material in copies[saved:GetAttribute("TestId")].cells do
		local x, z = string.match(key, "^(%-?%d+),(%-?%d+)$")
		painted[(tonumber(x) :: number + corner.X) .. "," .. (tonumber(z) :: number + corner.Z)] = material
	end
end)
local terrainMB = 50
roblox.implementMethod("SerializationService", "SerializeInstancesAsync", function(_, list)
	return buffer.create(if list[1]:IsA("Terrain") then math.floor(terrainMB * 1000000) else 0)
end)
local running = false
roblox.implementMethod("RunService", "IsRunning", function()
	return running
end)
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)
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

local mounted: { [string]: any } = {}
local function load(path: string): any
	local source = string.gsub(fs.readFile(path), 'game:GetService%("CollectionService"%)', "tags")
	-- Lune has no TerrainRegion.SizeInCells.
	source = string.gsub(source, "saved%.SizeInCells", "sizeOf(saved)")
	local environment: any = {
		sizeOf = function(saved)
			return copies[saved:GetAttribute("TestId")].size
		end,
		game = place,
		tags = tags,
		workspace = workspace,
		require = function(module)
			return mounted[module.Name]
		end,
		RaycastParams = {
			new = function()
				return {}
			end,
		},
		task = { wait = function() end },
	}
	for _, name in
		string.split(
			"Instance CFrame Vector3 Vector2 Color3 Enum Region3 Region3int16 Vector3int16 NumberRange "
				.. "NumberSequence NumberSequenceKeypoint ColorSequence",
			" "
		)
	do
		environment[name] = (roblox :: any)[name]
	end
	return luau.load(source, { debugName = path, environment = environment, injectGlobals = true })()
end
local tool = load("tools/studio/vr_showcase.luau")

-- ---------------------------------------------------------------------------------------------- the place

local function folder(name: string, parent: any): any
	local out = Instance.new("Folder")
	out.Name = name
	out.Parent = parent
	return out
end
local function part(
	name: string,
	size: any,
	x: number,
	y: number,
	z: number,
	parent: any,
	class: string?
): any
	local out = Instance.new((class or "Part") :: any) :: any
	out.Name = name
	out.Size = size
	out.CFrame = CFrame.new(CX + x, y, CZ + z)
	out.Anchored = true
	out.CanCollide = true
	out.Parent = parent
	return out
end
local function model(name: string, x: number, z: number, w: number, h: number, d: number, parent: any): any
	local out = Instance.new("Model")
	out.Name = name
	out.Parent = parent
	part("Koerper", Vector3.new(w, h, d), x, GROUND + h / 2, z, out)
	return out
end
local function marker(
	name: string,
	tag: string?,
	x: number,
	y: number,
	z: number,
	parent: any,
	guard: string?
): any
	local out = part(name, Vector3.new(2, 1, 2), x, y, z, parent)
	out.Transparency = 1
	out.CanCollide = false
	if tag then
		out:AddTag(tag)
	end
	out:SetAttribute("GuardSite", guard)
	return out
end

local village: any
local function buildPlace()
	for _, child in workspace:GetChildren() do
		if not child:IsA("Terrain") then
			child.Parent = nil
		end
	end
	painted = {}
	local root = folder("VierReiche", workspace)
	village = Instance.new("Model")
	village.Name = NAME
	village.Parent = root
	local buildings, props = folder("Buildings", village), folder("Props", village)
	local markers = folder("Markers", village)
	folder("Fx", village)
	local house = model("b01_env-elf-house-walkable", 100, 60, 50, 30, 38, buildings)
	house:SetAttribute("Role", "inn")
	model("b02_env-elf-tree-house", -120, 80, 41, 30, 20, buildings)
	model("b03_env-greenvale-house-walkable", -60, -150, 50, 30, 38, buildings)
	model("b04_env-hum-village-well", 40, 10, 8, 6, 8, buildings)
	model("b05_env-elf-moon-arch", 0, 190, 10, 20, 4, buildings)
	model("p001_placeholder-elf-statue", 30, -40, 6, 14, 6, props)
	model("p002_placeholder-elf-garden", -30, 40, 20, 3, 20, props)
	model("p003_env-mod-hum-barrel", 60, -30, 3, 4, 3, props)
	model("p004_env-mod-hum-barrel", 66, -30, 3, 4, 3, props):AddTag("LootContainer")
	model("p005_env-elf-lamp", 102, 62, 2, 5, 2, props)
	part("Rauch", Vector3.one, 100, 30, 60, village.Fx)
	marker("haus_loot", "LootContainer", 100, 9, 60, markers, "haus")
	marker("innen_loot", "LootContainer", -120, 9, 80, buildings["b02_env-elf-tree-house"])
	marker("hof_loot", "LootContainer", 20, 9, 120, markers, "haus")
	local camp = marker("haus_camp", "EnemyCamp", 100, 24, 62, markers, "haus")
	marker("SpawnPoint", nil, 104, 24, 62, camp)
	marker("dorf_camp", "EnemyCamp", -200, 9, 150, markers, NAME)
	-- One giant tree of vr_elfvillage.
	local old = Instance.new("Model")
	old.Name = "Elfenbaum_1_1"
	old.Parent = folder("Elfenbaeume", village)
	part("Stamm", Vector3.new(20, 80, 20), 200, 48, -120, old)
	part("Rampe", Vector3.new(8, 1, 8), 200, 9, -104, old)
	part("Deck", Vector3.new(90, 2, 90), 200, 38, -120, old)

	local wood = folder("elves", folder("VierReiche_Natur", workspace))
	local function plant(id: string, x: number, z: number, size: any, colour: any?): any
		local out = Instance.new("Model")
		out.Name = id
		out.Parent = wood
		local mesh = part(id, size, x, GROUND + size.Y / 2, z, out, "MeshPart")
		mesh.Color = colour or roblox.Color3.fromRGB(90, 130, 60)
		mesh:SetAttribute("Repaired", 2)
		mesh:AddTag("Irgendwas")
		if size.Y > 20 then
			local trunk = part("TrunkCollider", Vector3.new(16, 2, 2), x, GROUND + 8, z, out)
			trunk.CFrame = trunk.CFrame * CFrame.Angles(0, 0, math.pi / 2)
		end
		return out
	end
	local trees = { "silverleaf-tree-a-v2", "silverleaf-tree-b", "oak-a-v2", "oak-b", "birch-a-v2" }
	for index, id in trees do
		plant("env-veg-" .. id, 300 + index * 20, 200, Vector3.new(36, 40, 34))
	end
	plant("env-veg-oak-b", 250, 0, Vector3.new(36, 40, 34), roblox.Color3.fromRGB(150, 195, 205)).Name =
		"env-veg-oak-b"
	plant("env-veg-moon-willow", -250, 60, Vector3.new(30, 40, 30))
	for index, id in
		{
			"env-veg-holly-a",
			"env-veg-lumen-hazel",
			"env-veg-sapling-silver",
			"env-greenvale-bush",
			"env-greenvale-log",
			"env-greenvale-rock-a",
			"env-greenvale-stump",
		}
	do
		plant(id, 380, index * 12, Vector3.new(8, 5, 8))
	end
	for index, id in
		{
			"fern-a",
			"fernB",
			"moss-patch",
			"root-patch",
			"silver-roots",
			"silver-grass-a",
			"spirit-lily",
			"moonbell",
			"grass-tuft-b",
		}
	do
		part(id, Vector3.new(6, 1.5, 6), 395, GROUND + 0.7, index * 10, wood, "MeshPart").CanCollide = false
	end
end

local function snapshot(): { [string]: string }
	local out: { [string]: any } = {}
	for _, inst in workspace:GetDescendants() do
		local text = inst.ClassName .. table.concat(inst:GetTags(), " ")
		if inst:IsA("BasePart") and not inst:IsA("Terrain") then
			local list = { inst.CFrame:GetComponents() }
			for i, value in list do
				list[i] = string.format("%.6g", value) :: any
			end
			text ..= table.concat(list :: any, ",") .. tostring(inst.Size) .. tostring(inst.Color)
		end
		for _, key in { "GuardSite", "Role", "Authored" } do
			text ..= "|" .. tostring(inst:GetAttribute(key))
		end
		local path = inst:GetFullName()
		out[path] = out[path] or {}
		table.insert(out[path], text)
	end
	for path, list in out do
		table.sort(list)
		out[path] = table.concat(list, "/")
	end
	for ix = (CX - 460) // 4, (CX + 460) // 4 do
		for iz = (CZ - 460) // 4, (CZ + 460) // 4 do
			out[ix .. "," .. iz] = materialAt(ix, iz).Name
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

-- ---------------------------------------------------------------------------------------------- plan

buildPlace()
check("plan names the missing module", says(tool.plan(NAME), "vr_villages.luau"))
local toolFolder = folder("_VR_Tools", storage)
for name, file in { Villages = "vr_villages", ElfCity = "vr_elfcity" } do
	local module = Instance.new("ModuleScript")
	module.Name = name
	module.Parent = toolFolder
	mounted[name] = load("tools/studio/" .. file .. ".luau")
end
check(
	"unknown village and option",
	says(tool.plan("x"), "unknown") and says(tool.plan(NAME, { a = 1 }), "option")
)
running = true
check("nothing in a playtest", says(tool.build(NAME), "playtest") and says(tool.clear(NAME), "playtest"))
running = false

local before, storageBefore = snapshot(), storageNames()
local plan = tool.plan(NAME)
check("plan", plan.ok, plan.error)
check("plan writes nothing", difference(before, snapshot()) == nil and storageNames() == storageBefore)
print(
	plan.homeTrees,
	"home trees,",
	plan.homes,
	"homes,",
	plan.trees,
	"trees,",
	plan.plants,
	"plants,",
	plan.lamps,
	"lamps,",
	plan.campfires,
	"fires,",
	plan.paths,
	"paths,",
	plan.pathColumns,
	"path columns,",
	plan.paintCalls,
	"paint calls,",
	plan.triangles,
	"/",
	plan.fullTriangles,
	"triangles,",
	plan.estimatedMB,
	"MB"
)
check("three houses go, well and arch stay", plan.housesRemoved == 3)
check("homes for them", plan.homes >= 3 and plan.homeTrees >= 1 and plan.olderHomeTrees == 1)
check("triangles", plan.triangles <= 1200000 and plan.fullTriangles >= plan.triangles)
check("a real forest within the caps", plan.trees > 300 and plan.trees <= 900, plan.trees)
check("plants within the caps", plan.plants > 300 and plan.plants <= 2500, plan.plants)
check("paths to all homes and out", plan.unreached == 0 and plan.exits == 3)
check("lights and mood", plan.lamps > 10 and plan.campfires >= 2)
check("no flying ambient particles (Laub, Gluehwuermchen)", plan.emitters == 0, plan.emitters)
check("missing models are named", table.concat(plan.missingModels, " ") == "env-veg-birch-b mushroom-cluster")
local few = tool.plan(NAME, { trees = 50, plants = 60 })
check("opts.trees and opts.plants", few.ok and few.trees == 50 and few.plants <= 60)
check("opts.homeTriangles", says(tool.plan(NAME, { homeTriangles = 1000 }), "giant trees") == false)
check("opts.keep", tool.plan(NAME, { keep = { ["env-elf-tree-house"] = true } }).housesRemoved == 2)

-- ---------------------------------------------------------------------------------------------- build

check("build needs the kit library", says(tool.build(NAME), "VR_KitLib"))
local manifest = load("tools/studio/vr_kit_manifest.luau")
local kit = load("tools/studio/vr_kitplace.luau")
for _, bundle in manifest.bundles do
	local name = ({ elf = "KitElf1", dwarf = "KitDwarf1", peak = "KitPeak1" })[bundle.kit]
	if name then
		local source = Instance.new("Model")
		source.Name = name
		for _, list in { bundle.markers, bundle.meshes } do
			for _, mesh in list do
				local copy = Instance.new("MeshPart")
				copy.Name = mesh.name
				copy.Size = Vector3.new(table.unpack(mesh.size))
				copy.CFrame = CFrame.new(Vector3.new(table.unpack(mesh.center)))
				copy.Parent = source
			end
		end
		source.Parent = storage
	end
end
check("prepare", kit.prepare(manifest).ok)
storageBefore = storageNames()
local loot = {}
for _, inst in tags:GetTagged("LootContainer") do
	loot[inst] = true
end

local built = tool.build(NAME)
check("build", built.ok, built.error)
if built.ok then
	local out = workspace.VR_Showcase[NAME]
	check("paint is aligned", wrongPaint == nil, wrongPaint)
	check("the record is done", storage.VR_Showcase[NAME]:GetAttribute("State") == "done")
	check("a second build is refused", says(tool.build(NAME), "clear"))
	check("only well and arch stand", #village.Buildings:GetChildren() == 2)
	check(
		"placeholders and the plain barrel went, the searchable one stays",
		#village.Props:GetChildren() == 1 and village.Props:FindFirstChild("p004_env-mod-hum-barrel") ~= nil
	)
	local total = 0
	for _, inst in tags:GetTagged("LootContainer") do
		total += if loot[inst] then 1 else 100
	end
	check("the same loot containers", total == 4, total)
	check("marker counts", built.markersAfter.LootContainer == 4 and built.markersAfter.EnemyCamp == 2)
	check("loot stands in the new homes", #built.loot == 2 and built.loot[1].house and built.loot[2].house)
	local camp = village.Markers.haus_camp
	check(
		"guards come to the ground",
		math.abs(camp.CFrame.Position.Y - 9) < 0.01 and math.abs(camp.SpawnPoint.CFrame.Position.Y - 9) < 0.01
	)
	check(
		"garish trees went",
		workspace.VierReiche_Natur.elves:FindFirstChild("env-veg-moon-willow") == nil
			and #workspace.VierReiche_Natur.elves:GetChildren() < 24
	)
	local tagged, floating, low, trunks = 0, nil, nil, {}
	for _, inst in out:GetDescendants() do
		tagged += #inst:GetTags() + (if inst:GetAttribute("Repaired") then 1 else 0)
	end
	check(
		"no tags and markers on clones",
		tagged == 0 and out:FindFirstChild("SpawnPoint", true) == nil,
		tagged
	)
	for _, piece in out.Wald:GetChildren() do
		if piece.Name == "Krone" then
			local bottom = piece.CFrame.Position.Y - piece.Size.Y / 2
			floating = if bottom > GROUND then piece.Name else floating
			low = if piece.Size.Y < 79 or piece.Size.Y > 131 or piece.CanCollide then piece.Size.Y else low
		else
			table.insert(trunks, piece)
		end
	end
	for _, piece in out.Boden:GetChildren() do
		floating = if piece.CFrame.Position.Y - piece.Size.Y / 2 > GROUND then piece.Name else floating
	end
	check("nothing floats", floating == nil, floating)
	check("crowns are 80 to 130 studs tall and not solid", low == nil, low)
	local solid, blocked = true, nil
	for _, trunk in trunks do
		local p = trunk.CFrame.Position
		solid = solid and trunk.CanCollide and math.abs(trunk.CFrame.RightVector.Y) > 0.99
		if (p.X - CX - 200) ^ 2 + (p.Z - CZ + 120) ^ 2 < 45 ^ 2 then
			blocked = "deck"
		end
		for _, tag in { "LootContainer", "EnemyCamp" } do
			for _, inst in tags:GetTagged(tag) do
				local q = firstPart(inst) or inst
				if (q.CFrame.Position - p).Magnitude < 9 then
					blocked = inst.Name
				end
			end
		end
		if materialAt(p.X // 4, p.Z // 4) == Enum.Material.Water then
			blocked = "water"
		end
	end
	check("trunks are solid", solid and #trunks == built.trees)
	check("trunks keep off decks, water and markers", blocked == nil, blocked)
	check("water and paving stay", materialAt(CX // 4, CZ // 4) == Enum.Material.Cobblestone)
	local seen = {}
	for _, material in painted do
		seen[material.Name] = true
	end
	check("four ground materials", seen.Grass and seen.LeafyGrass and seen.Mud)
end

-- ---------------------------------------------------------------------------------------------- clear

pasteBroken = true
local broken = tool.clear(NAME)
check("a terrain that differs is reported", says(broken, "terrain") and broken.verified == false)
check("the record stays then", storage:FindFirstChild("VR_Showcase") ~= nil)
pasteBroken = false
local cleared = tool.clear(NAME)
check("clear is verified", cleared.ok and cleared.verified, cleared.error)
check("clear restores everything", difference(before, snapshot()) == nil, difference(before, snapshot()))
check("clear leaves nothing in the storage", storageNames() == storageBefore, storageNames())
check("a second clear is harmless", tool.clear(NAME).verified == true)

paintCalls, stopPaint = 0, 40
check("an error rolls back", says(tool.build(NAME), "rolled back"))
check("the rollback is exact", difference(before, snapshot()) == nil, difference(before, snapshot()))
paintCalls, pasteBroken = 0, true
check("a failed rollback says so", says(tool.build(NAME), "NOT rolled back"))
pasteBroken, stopPaint = false, nil
check("clear after an interrupted build", tool.clear(NAME).verified == true)
check("and it is exact", difference(before, snapshot()) == nil, difference(before, snapshot()))

terrainMB = 103
check("the size limit refuses", says(tool.build(NAME), "hard stop"))
check("the refusal leaves nothing", difference(before, snapshot()) == nil and storageNames() == storageBefore)
finish()
