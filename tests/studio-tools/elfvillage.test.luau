-- Run: lune run tests/studio-tools/elfvillage.test.luau
-- Dry run of tools/studio/vr_elfvillage.luau with the real vr_villages, vr_elfcity and vr_kitplace on a made-up
-- Silberwurzel and Lumenhold. Not covered: the real villages and their kit names, looks, physics, real sizes in MB.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("elfvillage")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum
local NAME, CASTLE = "village_silberwurzel", "castle_lumenhold"
local CX, CZ = -4700, -2900
local GROUND = 8

local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local storage = place:GetService("ServerStorage")
Instance.new("Terrain").Parent = workspace

-- ---------------------------------------------------------------------------------------------- engine stand-ins

local groundMaterial = Enum.Material.Grass
roblox.implementMethod("WorldRoot", "Raycast", function(_, from, way)
	if way.Y == 0 then
		return nil
	end
	return { Position = Vector3.new(from.X, GROUND, from.Z), Material = groundMaterial }
end)
local terrainMB, newMB, stashMB, serializeFails = 50, 1, 0, nil :: string?
roblox.implementMethod("SerializationService", "SerializeInstancesAsync", function(_, list)
	local name = list[1].Name
	assert(name ~= serializeFails, "cannot serialize")
	local size = if list[1]:IsA("Terrain")
		then terrainMB
		elseif name == "Elfenbaeume" then newMB
		elseif name == "VR_ElfVillage" then stashMB
		else 0
	return buffer.create(math.floor(size * 1000000))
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
local onWait: (() -> ())? = nil
local function load(path: string, patch: ((string) -> string)?): any
	local source = string.gsub(fs.readFile(path), 'game:GetService%("CollectionService"%)', "tags")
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
			task = {
				wait = function()
					if onWait then
						onWait()
					end
				end,
			},
		},
		injectGlobals = true,
	})()
end

local tool = load("tools/studio/vr_elfvillage.luau", function(source)
	return (
		string.gsub(
			source,
			"return M%s*$",
			"M.newTemplate, M.placeTemplate, M.construct = newTemplate, placeTemplate, construct\nreturn M"
		)
	)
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

-- kit, x, z (from the centre), w, d, height, role
local VILLAGE = {
	"env-elf-tree-house|-120|-60|41|20|30|house",
	"env-elf-tree-house|-60|90|41|20|30|house",
	"env-elf-tree-house|90|-100|41|20|30|house",
	"env-elf-tree-platform-small|20|-20|26|24|24|house",
	"env-elf-tree-platform-small|-140|50|26|24|24|house",
	"env-elf-house-walkable|100|60|50|38|30|inn",
	"env-greenvale-house-walkable|-20|-140|50|38|30|house",
	"env-hum-village-well|150|0|8|8|6|well",
	"env-elf-moon-arch|0|150|10|10|20|deco",
}
local CASTLE_MODELS = {
	"env-greenvale-crownkeep-keep|0|-120|48|49|90|hall",
	"env-greenvale-crownkeep-gatehouse|0|190|50|29|50|gate",
	"env-mod-elf-wall-long|-200|0|8|200|40|wall",
	"env-mod-elf-wall-long|200|0|8|200|40|wall",
	"env-elf-house-walkable|-60|60|50|38|30|house",
	"env-elf-tree-house|80|60|41|20|30|house",
	"env-elf-tree-house|60|120|41|20|30|house",
}

local root: any, village: any
local function buildVillage(name: string, cx: number, cz: number, rows: { string }): any
	local out = Instance.new("Model")
	out.Name = name
	out.Parent = root
	local buildings = folder("Buildings", out)
	folder("Props", out)
	folder("Markers", out)
	folder("Fx", out)
	for index, row in rows do
		local f = string.split(row, "|")
		local n = {}
		for i = 2, 6 do
			n[i] = tonumber(f[i]) :: number
		end
		local model = Instance.new("Model")
		model.Name = string.format("b%02d_%s", index, f[1])
		model:SetAttribute("Role", f[7])
		model.Parent = buildings
		part(
			"Koerper",
			Vector3.new(n[4], n[6], n[5]),
			CFrame.new(cx + n[2], GROUND + n[6] / 2, cz + n[3]),
			model
		)
	end
	return out
end
local function marker(
	parent: any,
	name: string,
	tag: string?,
	x: number,
	y: number,
	z: number,
	guard: string?
): any
	local out = part(name, Vector3.new(2, 1, 2), CFrame.new(x, y, z), parent)
	out.Transparency = 1
	out.CanCollide = false
	if tag then
		out:AddTag(tag)
	end
	out:SetAttribute("GuardSite", guard)
	return out
end
local function buildPlace()
	for _, name in { "VierReiche", "VierReiche_Natur" } do
		local old = workspace:FindFirstChild(name)
		if old then
			old.Parent = nil
		end
	end
	root = folder("VierReiche", workspace)
	village = buildVillage(NAME, CX, CZ, VILLAGE)
	local castle = buildVillage(CASTLE, -6000, 400, CASTLE_MODELS)
	marker(castle.Markers, "burg_loot", "LootContainer", -6060, 9, 460, "burg")
	marker(castle.Markers, "burg_camp", "EnemyCamp", -6000, 9, 370, "burg")

	local markers, buildings = village.Markers, village.Buildings
	marker(markers, "haus_loot", "LootContainer", CX + 100, 9, CZ + 60, "haus")
	marker(markers, "talan_loot", "LootContainer", CX + 20, 30, CZ - 20, "haus")
	marker(markers, "hof_loot", "LootContainer", CX + 60, 9, CZ + 170, "haus")
	marker(
		buildings:FindFirstChild("b02_env-elf-tree-house"),
		"innen_loot",
		"LootContainer",
		CX - 60,
		9,
		CZ + 90,
		nil
	)
	local camp = marker(markers, "haus_camp", "EnemyCamp", CX + 130, 9, CZ + 130, "haus")
	marker(camp, "SpawnPoint", nil, CX + 136, 9, CZ + 130, nil)
	marker(camp, "SpawnPoint", nil, CX + 20, 33, CZ - 20, nil) -- stands up on a platform
	marker(markers, "dorf_camp", "EnemyCamp", CX - 170, 9, CZ + 100, NAME)
	-- A searchable barrel that is a loot container itself, in a house.
	local barrel = Instance.new("Model")
	barrel.Name = "p001_env-mod-hum-barrel"
	barrel.Parent = village.Props
	part("Fass", Vector3.new(3, 4, 3), CFrame.new(CX - 15, GROUND + 2, CZ - 140), barrel)
	barrel:AddTag("LootContainer")
	barrel:SetAttribute("GuardSite", "haus")
	local function prop(name: string, x: number, z: number, height: number)
		local model = Instance.new("Model")
		model.Name = name
		model.Parent = village.Props
		part("Ding", Vector3.new(3, height, 3), CFrame.new(CX + x, GROUND + height / 2, CZ + z), model)
	end
	prop("p002_env-elf-lamp", 98, 62, 4) -- in a removed house
	prop("p003_env-hum-village-well", -160, -100, 6)
	part("Rauch", Vector3.one, CFrame.new(CX + 98, 14, CZ + 62), village.Fx)
	-- A street of the village and one that runs below the decks.
	part("Pflaster", Vector3.new(400, 0.4, 8), CFrame.new(CX, GROUND, CZ + 20), folder("Wege", village))
	local wood = folder("elves", folder("VierReiche_Natur", workspace))
	for i = -14, 14 do
		for k = -14, 14 do
			local tall = (i + k) % 2 == 0
			part(
				if tall then "Baum" else "Farn",
				Vector3.new(4, if tall then 40 else 3, 4),
				CFrame.new(CX + i * 20, GROUND + (if tall then 20 else 1.5), CZ + k * 20),
				wood
			)
		end
	end
end

local function snapshot(): { [string]: string }
	local out, seen = {}, {}
	for _, inst in workspace:GetDescendants() do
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
		text ..= table.concat(list, " ")
		for _, key in { "GuardSite", "Role", "Authored" } do
			text ..= "|" .. tostring(inst:GetAttribute(key))
		end
		local path = inst:GetFullName()
		seen[path] = seen[path] or {}
		table.insert(seen[path], text)
	end
	for path, list in seen do
		table.sort(list)
		out[path] = table.concat(list, "|")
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

-- ---------------------------------------------------------------------------------------------- mounting

buildPlace()
check("plan names the missing module", says(tool.plan(NAME), "vr_villages.luau"))
local toolFolder = folder("_VR_Tools", storage)
for name, file in { Villages = "vr_villages", ElfCity = "vr_elfcity" } do
	local module = Instance.new("ModuleScript")
	module.Name = name
	module.Parent = toolFolder
	mounted[name] = load("tools/studio/" .. file .. ".luau")
end
check("unknown village", says(tool.plan("village_muehlfurt"), "unknown") and says(tool.build(), "unknown"))
check("missing village", says(tool.plan("village_laubruh"), "is missing"))
check("unknown and wrong options", says(tool.plan(NAME, { hardStop = 1 }), "unknown option"))
check(
	"the hard stop must be a number",
	says(tool.plan(NAME, { hardStopMB = "103" }), "must be a number")
		and says(tool.plan(NAME, { hardStopMB = 0 / 0 }), "positive")
)
running = true
check("nothing in a playtest", says(tool.build(NAME), "playtest") and says(tool.clear(NAME), "playtest"))
running = false

-- ---------------------------------------------------------------------------------------------- a group of trees

local C = mounted.ElfCity.shared
for count = 0, 3 do
	local template = tool.newTemplate(C, count)
	local plan = tool.placeTemplate(C, template, 0, 0, 40, 0, 1)
	local sink = tool.construct(C, { plan }, nil)
	local wrong = nil
	local grid = {}
	for _, solid in sink.solids do
		solid.inverse, solid.half = solid.cf:Inverse(), solid.size / 2
		local reach = solid.size.Magnitude / 2 + 2
		local at = solid.cf.Position
		for x = math.floor((at.X - reach) / 24), math.floor((at.X + reach) / 24) do
			for z = math.floor((at.Z - reach) / 24), math.floor((at.Z + reach) / 24) do
				local key = x * 100000 + z
				grid[key] = grid[key] or {}
				table.insert(grid[key], solid)
			end
		end
	end
	local function solidAt(p: any): any
		for _, solid in grid[math.floor(p.X / 24) * 100000 + math.floor(p.Z / 24)] or {} do
			local q, h = solid.inverse * p, solid.half
			if solid.shape == "Cylinder" then
				if math.abs(q.X) <= h.X and q.Y * q.Y + q.Z * q.Z <= h.Y ^ 2 then
					return solid
				end
			elseif math.abs(q.X) <= h.X and math.abs(q.Y) <= h.Y and math.abs(q.Z) <= h.Z then
				return solid
			end
		end
		return nil
	end
	local function walk(what: string, p: any, height: number)
		if solidAt(p - Vector3.new(0, 0.5, 0)) == nil then
			wrong = what .. ": no floor"
		end
		for y = 1.4, height, 1.7 do
			local solid = solidAt(p + Vector3.new(0, y, 0))
			if solid then
				wrong = what .. ": " .. solid.owner .. "." .. solid.what .. " at " .. y
			end
		end
	end
	local function direction(angle: number): any
		return Vector3.new(math.cos(math.rad(angle)), 0, math.sin(math.rad(angle)))
	end
	for _, tree in plan.trees do
		for _, stair in tree.stairs do
			local from = if stair.from == 0 then 0 else 30
			local rise = (if stair.to == 1 then 30 else 76) - from
			for step = 3, 97 do
				for _, off in { -4, 0, 4 } do
					local way = direction(tree.yaw + 35 + 290 * step / 100)
						* ((tree.R + tree.inner) / 2 + off)
					local at = Vector3.new(tree.x, from + rise * step / 100, tree.z) + way
					walk(tree.id .. " stair " .. stair.to, at, 10)
				end
			end
		end
	end
	for _, bridge in plan.bridges do
		local along = direction(bridge.direction)
		for t = 1, bridge.length - 1, 4 do
			local s = t % 60 / 60
			walk(bridge.id, Vector3.new(bridge.x, bridge.y - 10 * s * (1 - s), bridge.z) + along * t, 10)
		end
	end
	local kinds = 0
	for _, house in sink.houses do
		if not house.root then
			kinds += 1
			for z = 20, 4, -1 do
				for _, x in { -5.4, 0, 5.4 } do
					walk(
						house.site .. " door",
						(house.frame * CFrame.new(x, 0, z)).Position,
						if z < 9 then 12 else 14
					)
				end
			end
		end
	end
	check(count + 1 .. " trees: stairs, bridges and doors are free", wrong == nil, wrong)
	check(count + 1 .. " trees: houses", kinds == 4 + 2 * count, kinds)
	check(
		count + 1 .. " trees: only recorded camps",
		#sink.camps == 0 and #sink.chests >= kinds,
		#sink.chests
	)
	print(count + 1 .. " trees:", sink.triangles, "triangles,", sink.parts, "parts,", sink.meshes, "meshes")
end

-- ---------------------------------------------------------------------------------------------- plan

local before, storageBefore = snapshot(), storageNames()
local plan = tool.plan(NAME)
check("plan", plan.ok, plan.error)
check("plan writes nothing", difference(before, snapshot()) == nil and storageNames() == storageBefore)
local counts = {}
for _, row in plan.kits or {} do
	counts[row.kit] = row.action .. row.count
end
check("plan lists every model", #plan.models == #VILLAGE)
check(
	"plan counts the kits",
	counts["env-elf-tree-house"] == "stash3"
		and counts["env-elf-tree-platform-small"] == "stash2"
		and counts["env-elf-house-walkable"] == "stash1"
		and counts["env-greenvale-house-walkable"] == "stash1"
		and counts["env-hum-village-well"] == "keep1"
		and counts["env-elf-moon-arch"] == "keep1"
)
check("the budget holds", plan.triangles <= plan.triangleBudget and plan.triangles > 0, plan.triangles)
check("a village has several houses", plan.houses >= 5, plan.houses)
print(
	"village:",
	plan.trees,
	"trees,",
	plan.houses,
	"houses,",
	plan.triangles,
	"triangles,",
	plan.estimatedMB,
	"MB"
)
local small = tool.plan(NAME, { triangles = 1000 })
check("a tiny budget is refused, the list stays", says(small, "budget") and #small.models == #VILLAGE)
local one = tool.plan(NAME, { groups = 1 })
check("opts.groups", one.ok and #one.groups == 1)
local kept =
	tool.plan(NAME, { keep = { ["env-elf-tree-house"] = true }, swap = { ["env-elf-moon-arch"] = true } })
check("opts.keep and opts.swap", kept.stashed == 5, kept.stashed)
groundMaterial = Enum.Material.Cobblestone
check("never on paving", says(tool.plan(NAME), "no group") and tool.plan(NAME).rejected.paving > 0)
groundMaterial = Enum.Material.Grass
local everything = tool.plan()
check("plan of all villages names the missing ones", says(everything, "village_laubruh is missing"))
check("plan of all villages has the lists", #everything.villages[CASTLE].models == #CASTLE_MODELS)

-- ---------------------------------------------------------------------------------------------- build

check("build needs the kit library", says(tool.build(NAME), "VR_KitLib"))
local manifest = load("tools/studio/vr_kit_manifest.luau")
local kit = load("tools/studio/vr_kitplace.luau")
for _, bundle in manifest.bundles do
	local name = ({ elf = "KitElf1", dwarf = "KitDwarf1", peak = "KitPeak1" })[bundle.kit]
	if name then
		local model = Instance.new("Model")
		model.Name = name
		for _, list in { bundle.markers, bundle.meshes } do
			for _, mesh in list do
				local copy = Instance.new("MeshPart")
				copy.Name = mesh.name
				copy.Size = Vector3.new(table.unpack(mesh.size))
				copy.CFrame = CFrame.new(Vector3.new(table.unpack(mesh.center)))
				copy.Parent = model
			end
		end
		model.Parent = storage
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
local out = village:FindFirstChild("Elfenbaeume")
if built.ok then
	check("the record is done", storage.VR_ElfVillage[NAME]:GetAttribute("State") == "done")
	check("the lock is released", storage:FindFirstChild("VR_VillagesLock") == nil)
	check("a second build is refused", says(tool.build(NAME), "clear") and says(tool.plan(NAME), "clear"))
	check("only the kept models stand", #village.Buildings:GetChildren() == 2)
	local real = 1 + #out:GetDescendants()
	check(
		"the estimate covers the real instances", -- a few glowing meshes have no SurfaceAppearance
		real <= built.newInstances and built.newInstances < real * 1.05,
		real .. "/" .. built.newInstances
	)
	local same, total = true, 0
	for _, inst in tags:GetTagged("LootContainer") do
		same = same and loot[inst] == true
		total += 1
	end
	check("the same loot containers", same and total == 6, total)
	check(
		"the new trees have no markers",
		#out:GetDescendants() > 0 and out:FindFirstChild("SpawnPoint", true) == nil
	)
	local inside = village.Markers:FindFirstChild("innen_loot")
	check(
		"loot inside a model comes out and keeps its guard",
		inside and inside:GetAttribute("GuardSite") == NAME
	)
	check(
		"loot of the yard stays",
		village.Markers.hof_loot.CFrame.Position == Vector3.new(CX + 60, 9, CZ + 170)
	)
	-- Every moved container stands on a floor of the new trees or on the ground.
	local floating, housed = nil, 0
	for _, row in built.loot do
		housed += if row.house then 1 else 0
	end
	for _, inst in { inside, village.Markers.haus_loot, village.Markers.talan_loot } do
		local p = inst.CFrame.Position
		local onFloor = math.abs(p.Y - GROUND - 1) < 0.01
		for _, piece in out:GetDescendants() do
			if piece:IsA("Part") and piece.CanCollide then
				local half = piece.Size / 2
				for _, down in { 1.1, 1.3 } do
					local q = piece.CFrame:Inverse() * (p - Vector3.new(0, down, 0))
					if piece.Shape == Enum.PartType.Cylinder then
						onFloor = onFloor or (math.abs(q.X) <= half.X and q.Y ^ 2 + q.Z ^ 2 <= half.Y ^ 2)
					else
						onFloor = onFloor
							or (
								math.abs(q.X) <= half.X
								and math.abs(q.Y) <= half.Y
								and math.abs(q.Z) <= half.Z
							)
					end
				end
			end
		end
		floating = if onFloor then floating else inst.Name
	end
	check("moved loot stands on a floor", floating == nil, floating)
	check("loot moved into houses", #built.loot == 4 and housed >= 1, housed)
	local onGround = true
	for _, child in village.Markers.haus_camp:GetChildren() do
		onGround = onGround and math.abs(child.CFrame.Position.Y - 9) < 0.01
	end
	check("no guard hangs in the air", onGround and built.guardsGrounded == 1, built.guardsGrounded)
	check(
		"camps did not move",
		village.Markers.haus_camp.CFrame.Position == Vector3.new(CX + 130, 9, CZ + 130)
	)
	check("the street stays", village.Wege:FindFirstChild("Pflaster") ~= nil)
	check(
		"the lamp and the smoke of the house went, the well stays",
		village.Props:FindFirstChild("p002_env-elf-lamp") == nil
			and village.Props:FindFirstChild("p003_env-hum-village-well") ~= nil
			and #village.Fx:GetChildren() == 0
	)
	local crossing = nil
	for _, group in built.groups do
		for _, plant in workspace.VierReiche_Natur.elves:GetChildren() do
			local p = plant.CFrame.Position
			if (p.X - group.x) ^ 2 + (p.Z - group.z) ^ 2 < 38 ^ 2 then
				crossing = plant.Name
			end
		end
	end
	check("no plant in a trunk", crossing == nil and built.plantsStored > 0, crossing)
	-- Solid parts of the trunks and stairs near the ground keep off the street and the kept models.
	local street = nil
	for _, piece in out:GetDescendants() do
		if
			piece:IsA("Part")
			and piece.CanCollide
			and piece.CFrame.Position.Y - piece.Size.Magnitude / 2 < GROUND + 10
		then
			if math.abs(piece.CFrame.Position.Z - CZ - 20) < 6 then
				street = piece.Name
			end
		end
	end
	check("nothing solid on the street", street == nil, street)
end

-- ---------------------------------------------------------------------------------------------- clear

local cleared = tool.clear(NAME)
check("clear is verified", cleared.ok and cleared.verified == true, cleared.error)
check(
	"clear restores everything exactly",
	difference(before, snapshot()) == nil,
	difference(before, snapshot())
)
check("clear leaves nothing in the storage", storageNames() == storageBefore, storageNames())
check("a second clear is harmless", tool.clear(NAME).ok and difference(before, snapshot()) == nil)

check("build again", tool.build(NAME).ok)
storage.VR_ElfVillage[NAME].Lager:FindFirstChild("p002_env-elf-lamp", true).Ding.CFrame = CFrame.new(0, 0, 0)
local changed = tool.clear(NAME)
check(
	"clear reports a difference",
	changed.ok == false and changed.verified == false and says(changed, "differs")
)
buildPlace()
before = snapshot()

local castle = tool.build(CASTLE)
check("castle", castle.ok, castle.error)
if castle.ok then
	print("castle:", castle.trees, "trees,", castle.houses, "houses")
	local names = {}
	for _, model in root[CASTLE].Buildings:GetChildren() do
		table.insert(names, model.Name)
	end
	check("walls, keep and gate stay", #names == 4, table.concat(names, " "))
end
check("castle clear", tool.clear(CASTLE).verified == true and difference(before, snapshot()) == nil)

-- ---------------------------------------------------------------------------------------------- size

terrainMB, newMB = 100.4, 0.5
check("100.4 MB are no obstacle", tool.build(NAME).ok)
stashMB = 1.5
check("the stash counts", math.abs(tool.size().total - 101.9) < 0.01, tool.size().total)
check(
	"the stash counts for the next village",
	says(tool.build(CASTLE, { hardStopMB = 102.2 }), "hard stop is 102.2")
)
stashMB = 0
check("clear after the size build", tool.clear(NAME).ok)
terrainMB = 102.9999
check("the estimate stops the build", says(tool.build(NAME), "about") and says(tool.build(NAME), "is 103 MB"))
terrainMB, newMB = 100.4, 2.7
check("the measured size stops the build", says(tool.build(NAME), "the map would measure 103"))
newMB, stashMB = 0.5, 3
local over = tool.build(NAME)
check("too big afterwards rolls back", says(over, "rolled back: the map measures"), over.error)
stashMB = 0
check("a higher limit is allowed", tool.build(NAME, { hardStopMB = 110 }).ok and tool.clear(NAME).ok)
for _, name in { "Terrain", "Elfenbaeume" } do
	serializeFails = name
	check("unmeasurable " .. name .. " is refused", says(tool.build(NAME), "cannot be measured"))
end
serializeFails = nil
check(
	"the refusals leave nothing",
	difference(before, snapshot()) == nil and storageNames() == storageBefore,
	difference(before, snapshot()) or storageNames()
)

-- ---------------------------------------------------------------------------------------------- rollback

local V = mounted.Villages.shared
local store = V.store
V.store = function(record, list, kind)
	store(record, list, kind)
	if kind == "other" then
		village.Markers.hof_loot:RemoveTag("LootContainer")
	end
end
local differs = tool.build(NAME)
village.Markers.hof_loot:AddTag("LootContainer")
check("a lost container rolls back", says(differs, "rolled back: the loot containers"), differs.error)
check("the rollback is exact", difference(before, snapshot()) == nil, difference(before, snapshot()))

V.store = function(record, list, kind)
	if kind == "other" then
		list = { list[1], list[2] }
	end
	store(record, list, kind)
	assert(kind ~= "other", "stopped by the test")
end
local restore = V.restore
V.restore = function()
	return { ok = false, error = "restore is out of order" }
end
local stuck = tool.build(NAME)
check("a failed rollback says so", says(stuck, "NOT rolled back"), stuck.error)
check(
	"its loot is still in the world",
	#tags:GetTagged("LootContainer") == 6,
	#tags:GetTagged("LootContainer")
)
V.store, V.restore = store, restore
local late = tool.clear(NAME)
check("clear puts an interrupted build right", late.ok and late.verified, late.error)
check(
	"nothing is left of it",
	difference(before, snapshot()) == nil and storageNames() == storageBefore,
	difference(before, snapshot()) or storageNames()
)
finish()
