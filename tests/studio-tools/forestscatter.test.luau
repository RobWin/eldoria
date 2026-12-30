-- Run: lune run tests/studio-tools/forestscatter.test.luau
-- Dry run of tools/studio/vr_forestscatter.luau on a synthetic place with made-up uploads. Not covered: the real
-- uploads, the real place, sizes on disk and the look.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("forestscatter")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum
local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local replicated = place:GetService("ReplicatedStorage")
local storage = place:GetService("ServerStorage")
Instance.new("Terrain").Parent = workspace

local running = false
roblox.implementMethod("RunService", "IsRunning", function()
	return running
end)
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)
roblox.implementMethod("PVInstance", "GetPivot", function(self)
	return if self:IsA("Model") then self:FindFirstChildWhichIsA("BasePart").CFrame else self.CFrame
end)
local applied, applyLimit = 0, math.huge
roblox.implementMethod("MeshPart", "ApplyMesh", function(self, source)
	applied += 1
	if applied > applyLimit then
		error("ApplyMesh refused")
	end
	self.MeshId = source.MeshId
end)
roblox.implementMethod("WorldRoot", "Raycast", function(_, from)
	return { Position = Vector3.new(from.X, 20, from.Z) }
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
local bytes = 9000
roblox.implementMethod("SerializationService", "SerializeInstancesAsync", function()
	return buffer.create(bytes)
end)

local function pure(name: string): any
	return luau.load(
		fs.readFile("src/shared/Eldoria/" .. name .. ".luau"),
		{ debugName = name, injectGlobals = true }
	)()
end
local rules = luau.load(fs.readFile("src/shared/Eldoria/ForestScatterRules.luau"), {
	debugName = "ForestScatterRules",
	environment = {
		script = {
			Parent = { ForestScatterMap = pure("ForestScatterMap"), RealmRegions = pure("RealmRegions") },
		},
		require = function(target: any): any
			return target
		end,
	},
	injectGlobals = true,
})()
local function params()
	return {}
end
local tool = luau.load(fs.readFile("tools/studio/vr_forestscatter.luau"), {
	debugName = "vr_forestscatter",
	environment = {
		game = place,
		workspace = workspace,
		Instance = Instance,
		CFrame = CFrame,
		Color3 = roblox.Color3,
		Vector3 = Vector3,
		Enum = Enum,
		RaycastParams = { new = params },
		task = { wait = function() end },
		require = function()
			return rules
		end,
	},
	injectGlobals = true,
})()

local function make(class: string, name: string, parent: any): any
	local inst = Instance.new(class)
	inst.Name = name
	inst.Parent = parent
	return inst
end
local function part(
	parent: any,
	x: number,
	y: number,
	z: number,
	sx: number,
	sy: number,
	sz: number,
	yaw: number?
): any
	local p = make("Part", "Teil", parent)
	p.Size = Vector3.new(sx, sy, sz)
	p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(yaw or 0), 0)
	return p
end

check("refused without the buildings", tool.plan().ok == false)
local world = make("Folder", "VierReiche", workspace)
check("refused without the code sync", tool.bake().ok == false)
make("ModuleScript", "ForestScatterRules", make("Folder", "Eldoria", replicated))

local human = rules.RECTS[1]
local cx, cz = -2048, 7296
part(world, cx, 25, cz, 40, 20, 20) -- house
part(world, cx + 200, 25, cz, 160, 20, 2, 45) -- diagonal wall
part(world, cx, 120, cz + 200, 30, 4, 30) -- walkway far above
part(world, cx, -30, cz - 200, 30, 4, 30) -- cellar
local zone = part(world, cx - 200, 25, cz, 200, 50, 200) -- invisible zone
zone.Transparency, zone.CanCollide = 1, false
local door = part(make("Model", "Tuer", world), cx + 100, 25, cz + 300, 4, 8, 1)
door.Parent:AddTag("EldoriaOpenable")
local exit = part(workspace, cx - 300, 25, cz + 300, 1, 1, 1)
exit.Transparency, exit.CanCollide = 1, false
exit:AddTag("ExtractionPoint")
exit:SetAttribute("Radius", 70)
local nature = make("Folder", "VierReiche_Natur", workspace)
local planted = make("Folder", "humans", nature)
part(planted, cx + 400, 25, cz + 400, 30, 30, 30) -- a planted rock

-- Saved trees as vr_landscape leaves them: a model with one mesh and an upright trunk cylinder.
local MESHES = {
	["env-veg-oak-a"] = "rbxassetid://11",
	["env-veg-oak-b"] = "rbxassetid://12",
	["env-veg-spruce-large"] = "rbxassetid://13",
	["env-veg-silverleaf-tree-a"] = "rbxassetid://11",
	["env-veg-sapling-silver"] = "rbxassetid://14",
}
local function savedTree(name: string, x: number, z: number, height: number, color: any?, parent: any?)
	local model = make("Model", name, parent or planted)
	local mesh = make("MeshPart", "mesh", model)
	mesh.MeshId = MESHES[name]
	mesh.Size = Vector3.new(height * 0.8, height, height * 0.7)
	mesh.CFrame = CFrame.new(x, 20 + height / 2, z) * CFrame.Angles(0, 1, 0)
	mesh:SetAttribute("Repaired", 2)
	if color ~= nil then
		mesh.Color = color
	else
		make("SurfaceAppearance", "Look", mesh)
	end
	local trunk = make("Part", "TrunkCollider", model)
	trunk.Size = Vector3.new(height * 0.4, height * 0.08, height * 0.08)
	trunk.CFrame = CFrame.new(x, 20 + height * 0.2, z) * CFrame.Angles(0, 0, math.pi / 2)
	trunk.CanCollide = true
	return mesh
end
for i = 1, 11 do
	local color = if i % 2 == 0
		then roblox.Color3.fromRGB(86, 128, 52)
		else roblox.Color3.fromRGB(184, 108, 42)
	savedTree("env-veg-oak-a", cx - 480 + i * 60, cz - 300, 25 + i, color)
end
for i = 1, 4 do
	savedTree("env-veg-spruce-large", cx - 480 + i * 60, cz - 240, 50)
end
local camp = part(workspace, cx - 100, 25, cz - 440, 1, 1, 1)
camp.Transparency, camp.CanCollide = 1, false
camp:AddTag("EnemyCamp")
camp:SetAttribute("GuardSite", "village_x")
local chest = part(workspace, cx + 440, 25, cz - 440, 3, 3, 3)
chest:AddTag("LootContainer")
make("StringValue", "Pfad_1", make("Folder", "humans_Pfade", nature)).Value =
	string.format("%d,%d,%d,%d", cx - 400, cz - 400, cx - 200, cz - 400)
local boden = make("Folder", "humans_Boden", nature)
part(make("Folder", "Teil_100", boden), cx, 20, cz + 100, 5, 1, 5)
local outside = part(make("Folder", "Teil_200", boden), 0, 20, 0, 5, 1, 5)

-- A tree house of the elves: a deck 60 studs up with a guard, leaves beside it, another guard on the ground.
local houses = make("Folder", "VierReiche_Baumhaeuser", workspace)
houses:SetAttribute("Site_Silberrast", "-7000.000,20.000,-1200.000,30.000")
part(houses, -7000, 80, -1200, 60, 2, 60).Name = "Deck"
part(houses, -6900, 90, -1200, 60, 40, 60).Name = "env-elfkit-canopy-gold-a__leaves_up"
-- The same in an elf village below workspace.VierReiche.
local village = make("Folder", "Elfenbaeume", make("Folder", "village_laubruh", world))
part(village, -7200, 80, -900, 40, 2, 40)
local function guard(x: number, y: number, z: number, leash: any, points: { { number } })
	local marker = part(houses, x, y, z, 2, 1, 2)
	marker.Transparency, marker.CanCollide = 1, false
	marker:AddTag("EnemyCamp")
	marker:SetAttribute("GuardSite", "Silberrast")
	marker:SetAttribute("LeashRange", leash)
	for _, at in points do
		local point = part(marker, at[1], at[2], at[3], 2, 1, 2)
		point.Name = "SpawnPoint"
		point.Transparency, point.CanCollide = 1, false
	end
end
guard(-7000, 82, -1200, 50, { { -7000, 82, -1200 } })
guard(-7200, 20, -1200, 60, { { -7200, 20, -1200 }, { -7200, 20, -1200 }, { -7150, 20, -1200 } })

local plan = tool.plan()
check("plan works", plan.ok, plan.error)
check("plan writes nothing", replicated:FindFirstChild(rules.FOLDER) == nil)
check("old ground cover is counted per rectangle", plan.rects.human.boden == 1 and plan.rects.elf.boden == 0)
check("share is plausible", plan.rects.human.blocked > 0.005 and plan.rects.human.blocked < 0.1)
check("a deck is no obstacle on the ground", plan.rects.elf.blocked < 0.01 and plan.rects.elf.trunks == 0)
check("but one for trees", plan.rects.elf.high > 50 and plan.rects.human.high == 0)
check("the trial is the default", plan.tiles == 2 and plan.fits)
check("saved trunks are counted", plan.rects.human.trunks == 15)
check(
	"trees are planned from the saved ones",
	plan.realms.humans.templates == 2 and plan.realms.humans.trees > 300
)
check(
	"a realm without saved trees borrows the family it needs",
	plan.realms.elves.templates == 1 and plan.realms.elves.trees > 300 and plan.realms.elves.plants > 5000
)
-- The enemy zones of the two tree-house guards (106 and 125 studs) take part of the elf forest: 32 giants remain.
check("giants only in the elf forest", plan.realms.elves.giants > 20 and plan.realms.humans.giants == 0)
check("guard camps by marker and the camp at the unguarded chest", plan.zones == 4)
check("one elf site", plan.sites == 1)

local all = tool.plan("all")
check("all realms are covered", all.ok and all.tiles > 90, all.error or tostring(all.tiles))
for _, realm in { "humans", "elves", "dwarves", "orcs" } do
	check("plan of " .. realm, all.realms[realm].plants > 50000)
end
check("the trial stays part of it", all.rects.human ~= nil and all.rects.elf ~= nil)
check("an empty map costs little", all.maskBytes < 5000 and all.fits)
local orcs = tool.plan("orcs")
check("one realm", orcs.ok and orcs.tiles < all.tiles and orcs.rects.elf == nil)
check("a list of rectangles", tool.plan({ "human", "t_4_7" }).tiles == 2)
check(
	"unknown names are refused",
	tool.plan("gnomes").ok == false and tool.plan({ "human", "x" }).ok == false
)
check("nothing was written", replicated:FindFirstChild(rules.FOLDER) == nil)

local byId, broken = {}, nil :: string?
for name, spec in rules.SPECIES do
	byId[spec.assetId] = { name = name, spec = spec }
end
roblox.implementMethod("AssetService", "LoadAssetAsync", function(_, id)
	local entry = byId[id]
	local model = make("Model", entry.spec.source, nil)
	local mesh = make("MeshPart", "mesh", make("Model", "inner", model))
	mesh.Size = Vector3.new(table.unpack(entry.spec.size)) * (1 / (entry.spec.scale or 1)) -- as uploaded
	mesh.CFrame = CFrame.new(30, 40, 50)
	mesh.CanCollide = true
	make("SurfaceAppearance", "Look", mesh)
	make("Script", "Bad", mesh)
	if entry.name == broken then
		make("MeshPart", "second", model)
	end
	return model
end)

local result = tool.bake()
check("bake works", result.ok, result.error)
local needed = rules.speciesOf({ rules.RECTS[1], rules.RECTS[2] })
local species = 0
for _ in needed do
	species += 1
end
check("bake reports", species == 15 and result.templates == 18 and result.bytes == bytes)
local folder = replicated:FindFirstChild(rules.FOLDER)
for name in needed do
	local spec = rules.SPECIES[name]
	local mesh = folder:FindFirstChild(name)
	local ok = mesh ~= nil
		and mesh:IsA("MeshPart")
		and mesh.Anchored
		and not (mesh.CanCollide or mesh.CanQuery or mesh.CanTouch or mesh.CastShadow)
		and #mesh:GetChildren() == 1
		and (mesh.CFrame.Position - Vector3.new(0, spec.size[2] / 2, 0)).Magnitude < 0.001
	check("template " .. name, ok)
	local toy = string.sub(spec.source, 1, 8) == "env-toy-"
	check(
		"size and colour of " .. name,
		math.abs(mesh.Size.X - spec.size[1]) < 0.01
			and math.abs(mesh.Size.Y - spec.size[2]) < 0.01
			and (mesh.Color == roblox.Color3.new(1, 1, 1)) == toy
			and (mesh:GetAttribute("Spielzeug") == true) == toy
	)
end

check("species of other realms are left out", folder:FindFirstChild("ashFern") == nil)
local oak = folder:FindFirstChild("Baum_2")
local tree = rules.readTree(oak)
check(
	"tiles and tree count for the client",
	folder:GetAttribute("Tiles") == "human,elf" and folder:GetAttribute("Trees") == 3
)
check("the most frequent tree comes first", tree.realm == "humans" and tree.weight == 11)
check("families", tree.family == "broadleaf" and rules.readTree(folder.Baum_3).family == "conifer")
check(
	"the template is the median tree",
	math.abs(tree.height - 31) < 0.01 and math.abs(tree.trunk - 31 * 0.08) < 0.01
)
check("crown across the trunk", math.abs(tree.width - 31 * 0.8) < 0.01)
check("sizes vary like the saved ones", tree.scaleMin < 0.9 and tree.scaleMax > 1.1)
check("crowns without a texture are painted by the client", oak:GetAttribute("Paint") == true)
check(
	"textured trees keep their look",
	folder.Baum_3:GetAttribute("Paint") == nil and #folder.Baum_3:GetChildren() == 1
)
check(
	"tree template is clean",
	oak.Anchored
		and not (oak.CanCollide or oak.CanQuery or oak.CanTouch)
		and oak:GetAttribute("Repaired") == nil
		and math.abs(oak.CFrame.Position.Y - 15.5) < 0.01
		and math.abs(oak.CFrame.Position.X) < 0.01
)
local zones = rules.decodeZones(folder.Zonen.Value)
local function zoneAt(x: number, z: number): any
	for _, entry in zones do
		if entry.x == x and entry.z == z then
			return entry.r
		end
	end
	return nil
end
-- Area x 1.5 x 1.3 + 8 around the marker: 90 by default (both camps), else the LeashRange (50 and 60; the spawn points
-- lie within it, so it does not grow). A guard on a deck counts like one on the ground: enemies walk down.
check(
	"enemy reach without spawn points",
	zoneAt(cx - 100, cz - 440) == 184 and zoneAt(cx + 440, cz - 440) == 184
)
check("enemy reach of the leash as area", zoneAt(-7000, -1200) == 106 and zoneAt(-7200, -1200) == 125)
check("one zone per marker", #zones == 4 and zoneAt(-7150, -1200) == nil)
local sites = rules.decodeZones(folder.Haine.Value)
check(
	"site of the tree house",
	#sites == 1 and sites[1].x == -7000 and sites[1].z == -1200 and sites[1].r == 180
)
local elf = rules.RECTS[2]
local elfMask = rules.decodeMask(elf, folder.Maske_elf.Value)
local function at(plane: any, x: number, z: number): boolean
	return plane[(z - elf.z0) // 8 * 128 + (x - elf.x0) // 8] == true
end
check("deck in the plane of the trees", at(elfMask.high, -7000, -1200) and at(elfMask.high, -6972, -1172))
check("deck of a village", at(elfMask.high, -7200, -900) and not at(elfMask.floor, -7200, -900))
check("leaves are not", not at(elfMask.high, -6890, -1200) and not at(elfMask.floor, -6890, -1200))
check("a marker on a deck keeps nothing free below", not at(elfMask.floor, -7000, -1200))
check("a guard marker on the ground does", at(elfMask.floor, -7200, -1200))

local value = folder:FindFirstChild("Maske_human")
check("mask key", value:GetAttribute("Key") == rules.maskKey(human))
local mask = rules.decodeMask(human, value.Value)
local function free(x: number, z: number): boolean
	return not mask.floor[(z - human.z0) // 8 * 128 + (x - human.x0) // 8]
end
check("building blocked", not free(cx, cz) and not free(cx + 21, cz + 11))
check("beside the building free", free(cx, cz + 40))
check("diagonal wall blocked", not free(cx + 200 + 40, cz - 40) and not free(cx + 200 - 40, cz + 40))
check("corner beside the diagonal wall free", free(cx + 200 + 40, cz + 40))
check("far above and far below do not block", free(cx, cz + 200) and free(cx, cz - 200))
check("invisible zone does not block", free(cx - 200, cz + 50))
check("door blocked", not free(cx + 100, cz + 300 + 12))
check("extraction point blocked with its own radius", not free(cx - 300 + 65, cz + 300))
check("footpath blocked", not free(cx - 300, cz - 400) and free(cx - 300, cz - 370))
check("planted trees do not block", free(cx + 400, cz + 400))

check(
	"saved trunk in its plane",
	mask.trunks[(cz - 300 - human.z0) // 8 * 128 + (cx - 420 - human.x0) // 8] == true
)
check("saved trunk does not block the floor", free(cx - 420, cz - 300))

broken = "bluebell"
local failed = tool.bake()
check("an upload with two parts is refused", failed.ok == false, failed.error)
broken = nil
bytes = 700000
check("too large is refused", tool.bake().ok == false)
bytes = 9000
check("the earlier bake is still there", folder.Parent == replicated)
tool.bake()
local count = 0
for _, child in replicated:GetChildren() do
	count += if child.Name == rules.FOLDER then 1 else 0
end
check("a second bake replaces the first", count == 1 and folder.Parent == nil)

check("hide old ground cover", tool.boden("human", true).moved == 1 and tool.plan().rects.human.boden == 0)
check("outside stays", outside:IsDescendantOf(boden))
check("show it again", tool.boden("human", false).moved == 1 and tool.plan().rects.human.boden == 1)
check("nothing left in storage", #storage:GetChildren() == 0)
check("unknown rectangle", tool.boden("orc", true).ok == false)
check("clear", tool.clear().removed == true and replicated:FindFirstChild(rules.FOLDER) == nil)
-- One family per area: oaks in conifer ground are swapped, all other crowns turn green; and all of it back again.
local function snapshot(): string
	local list = {}
	for _, inst in nature:GetDescendants() do
		if inst:IsA("MeshPart") then
			local look = if inst:FindFirstChildOfClass("SurfaceAppearance") then "textur" else "farbe"
			local extra = 0
			for name in inst:GetAttributes() do
				extra += if name ~= "Repaired" then 1 else 0
			end
			table.insert(
				list,
				table.concat({
					inst.MeshId,
					look,
					extra,
					tostring(inst.Size),
					tostring(inst.CFrame),
					tostring(inst.Color),
				}, " ")
			)
		end
	end
	return table.concat(list, "\n")
end
local coniferAt, leafAt = nil :: any, nil :: any
for x = -2000, 800, 40 do
	for z = -1500, 6000, 40 do
		if rules.realmAt(x, z) == "humans" then
			if rules.familyAt("humans", x, z) == "conifer" then
				coniferAt = coniferAt or { x, z }
			else
				leafAt = leafAt or { x, z }
			end
		end
	end
end
local orange, pink = roblox.Color3.fromRGB(184, 108, 42), roblox.Color3.fromRGB(225, 130, 170)
local wrong = savedTree("env-veg-oak-a", coniferAt[1], coniferAt[2], 40, orange)
local right = savedTree("env-veg-oak-b", leafAt[1], leafAt[2], 40, orange)
local elvesFolder = make("Folder", "elves", nature)
local silver = savedTree("env-veg-silverleaf-tree-a", -7000, -900, 76, pink, elvesFolder)
savedTree("env-veg-sapling-silver", -7040, -900, 16, pink, elvesFolder)
local rock = make("MeshPart", "rock", make("Model", "env-greenvale-rock-d", planted))
rock.MeshId = "rbxassetid://99"
local before = snapshot()
local dry = tool.unify(nil, true)
check(
	"counting changes nothing",
	dry.ok and snapshot() == before and storage:FindFirstChild("EldoriaForestScatter_Muster") == nil
)
local done = tool.unify()
check(
	"the same numbers",
	done.realms.humans.swapped == dry.realms.humans.swapped and done.realms.humans.swapped >= 1
)
check("trees of the realms", done.realms.humans.trees == 17 and done.realms.elves.recoloured == 2)
check(
	"oak on conifer ground is a spruce",
	wrong.MeshId == "rbxassetid://13" and wrong:FindFirstChildOfClass("SurfaceAppearance") ~= nil
)
check(
	"it stands on the same ground",
	math.abs(wrong.CFrame.Position.Y - wrong.Size.Y / 2 - 20) < 0.01
		and math.abs(wrong.CFrame.Position.X - coniferAt[1]) < 0.01
)
local function green(inst: any): boolean
	return inst.Color.G > inst.Color.R and inst.Color.R > inst.Color.B
end
check("oak on broadleaf ground is green", right.MeshId == "rbxassetid://12" and green(right))
check("no pink elf trees", green(silver) and silver.Parent.Parent == elvesFolder)
local after = snapshot()
check("a second run changes nothing", tool.unify().ok and snapshot() == after)
local mixed = 0
for _, model in planted:GetChildren() do
	local mesh = model:FindFirstChildOfClass("MeshPart")
	local stem = model:FindFirstChild("TrunkCollider")
	if mesh ~= nil and stem ~= nil then
		local family = if mesh.MeshId == "rbxassetid://13" then "conifer" else "broadleaf"
		mixed += if rules.familyAt("humans", stem.CFrame.Position.X, stem.CFrame.Position.Z) ~= family
			then 1
			else 0
	end
end
check("no wrong family is left", mixed == 0, tostring(mixed))
check("the bake still finds both families", tool.plan().realms.humans.templates >= 2)
check("unknown realm", tool.unify("gnomes").ok == false and tool.restore("gnomes").ok == false)
check(
	"restore of one realm keeps the samples",
	tool.restore("elves").restored == 2 and #storage:GetChildren() == 1
)
check("restore", tool.restore().ok and snapshot() == before)
check("no samples left", #storage:GetChildren() == 0)

-- A dry run writes nothing, not even into a samples folder that is already there.
local stale = make("Folder", "EldoriaForestScatter_Muster", storage)
make("MeshPart", "old-sample", stale)
check(
	"dry run leaves an existing samples folder alone",
	tool.unify(nil, true).ok
		and #storage:GetChildren() == 1
		and #stale:GetChildren() == 1
		and snapshot() == before
)
stale:Destroy()
check("storage is empty again", #storage:GetChildren() == 0)

-- An unify that stops half way can still be restored: the samples are in ServerStorage from the first change on.
check("there are several swaps to interrupt", dry.realms.humans.swapped + dry.realms.elves.swapped >= 2)
applied, applyLimit = 0, 1
local finished = pcall(tool.unify)
applyLimit = math.huge
check("the unify was interrupted after one swap", not finished and applied == 2)
local kept = storage:FindFirstChild("EldoriaForestScatter_Muster")
check("the samples are in ServerStorage", kept ~= nil and #kept:GetChildren() >= 1)
check("one tree changed", snapshot() ~= before)
check("restore returns the state before", tool.restore().ok and snapshot() == before)
check("no samples left after the restore", #storage:GetChildren() == 0)

-- Toy trees (vr_toytrees) are left alone, also with a unify record whose sample is gone, and are no source for a swap.
local toys = 0
for _, mesh in nature:GetDescendants() do
	if mesh:IsA("MeshPart") and mesh.MeshId == "rbxassetid://11" and mesh:IsDescendantOf(planted) then
		mesh:SetAttribute("Spielzeug", true)
		mesh:SetAttribute("VorMesh", "gone")
		toys += 1
	end
end
local function toyState(): string
	local list = {}
	for _, mesh in nature:GetDescendants() do
		if mesh:IsA("MeshPart") and mesh:GetAttribute("Spielzeug") then
			local size, color = tostring(mesh.Size), tostring(mesh.Color)
			table.insert(list, mesh.MeshId .. size .. color .. tostring(mesh:GetAttribute("VorMesh")))
		end
	end
	return table.concat(list, "\n")
end
local toyBefore = toyState()
check("unify skips toy trees", toys == 12 and tool.unify().ok and toyState() == toyBefore)
local toyRestore = tool.restore()
check("restore skips toy trees", toyRestore.ok and toyState() == toyBefore, toyRestore.error)
check("bake with toy trees", tool.bake().ok)
local toyTemplates, painted = 0, 0
for _, child in replicated:FindFirstChild(rules.FOLDER):GetChildren() do
	if child:GetAttribute("Spielzeug") == true then
		toyTemplates += 1
		painted += if child:GetAttribute("Paint") == true then 1 else 0
	end
end
check("toy templates are marked and not painted", toyTemplates >= 1 and painted == 0, toyTemplates)

running = true
check("unify is refused in a playtest", tool.unify().ok == false and tool.restore().ok == false)
check("refused in a playtest", tool.bake().ok == false)
finish()
