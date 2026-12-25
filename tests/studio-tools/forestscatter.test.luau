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
local function savedTree(name: string, x: number, z: number, height: number, color: any?)
	local model = make("Model", name, planted)
	local mesh = make("MeshPart", "mesh", model)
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

local plan = tool.plan()
check("plan works", plan.ok, plan.error)
check("plan writes nothing", replicated:FindFirstChild(rules.FOLDER) == nil)
check("old ground cover is counted per rectangle", plan.rects.human.boden == 1 and plan.rects.elf.boden == 0)
check("share is plausible", plan.rects.human.blocked > 0.005 and plan.rects.human.blocked < 0.1)
check("the empty rectangle is free", plan.rects.elf.blocked == 0 and plan.rects.elf.trunks == 0)
check("the trial is the default", plan.tiles == 2 and plan.fits)
check("saved trunks are counted", plan.rects.human.trunks == 15)
check(
	"trees are planned from the saved ones",
	plan.realms.humans.templates == 2 and plan.realms.humans.trees > 300
)
check(
	"a realm without saved trees has floor only",
	plan.realms.elves.trees == 0 and plan.realms.elves.plants > 5000
)
check("guard camp and the camp at the unguarded chest", plan.zones == 2)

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
	mesh.Size = Vector3.new(table.unpack(entry.spec.size))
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
check("bake reports", species == 15 and result.templates == 17 and result.bytes == bytes)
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
end

check("species of other realms are left out", folder:FindFirstChild("ashFern") == nil)
local oak = folder:FindFirstChild("Baum_1")
local tree = rules.readTree(oak)
check(
	"tiles and tree count for the client",
	folder:GetAttribute("Tiles") == "human,elf" and folder:GetAttribute("Trees") == 2
)
check("the most frequent tree comes first", tree.realm == "humans" and tree.weight == 11)
check(
	"the template is the median tree",
	math.abs(tree.height - 31) < 0.01 and math.abs(tree.trunk - 31 * 0.08) < 0.01
)
check("crown across the trunk", math.abs(tree.width - 31 * 0.8) < 0.01)
check("sizes vary like the saved ones", tree.scaleMin < 0.9 and tree.scaleMax > 1.1)
check("colours of the repaired trees", #rules.readColors(oak:GetAttribute("Colors")) == 2)
check(
	"textured trees keep their look",
	folder.Baum_2:GetAttribute("Colors") == nil and #folder.Baum_2:GetChildren() == 1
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
check("enemy reach", #zones == 2 and zones[1].r == 188 and zones[2].r == 140)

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
bytes = 300000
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
running = true
check("refused in a playtest", tool.bake().ok == false)
finish()
